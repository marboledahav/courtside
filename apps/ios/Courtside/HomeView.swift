import SwiftUI
import MapKit

// ============================================================
// Flighty-style shell on the SYSTEM tab bar.
//   TabView: Explore | Post (+) | My Hits | Search (role: .search,
//   the native detached button).
// The dashboard/schedule panes are drawn INSIDE tab content (like
// Flighty's flight list) — never modally presented — so the system
// bar stays live. ProbeView documents why a presented .sheet can't
// be used for a permanent pane: it renders above the bar and kills it.
// Transient surfaces (court/listing/create/profile/connections) are
// real modal sheets and may cover the bar briefly — that's correct.
// ============================================================

enum AppTab: Hashable {
    case explore, create, myHits, search
}

struct HomeView: View {
    @Environment(AppState.self) private var app

    @State private var tab: AppTab = {
        #if DEBUG
        ProcessInfo.processInfo.environment["START_TAB"] == "1" ? .myHits : .explore
        #else
        .explore
        #endif
    }()

    @State private var mode: ExploreMode = .available
    @State private var courts: [Court] = []
    @State private var listings: [MapListing] = []
    @State private var connections: [Connection] = []
    @State private var hits: [MyHit] = []
    @State private var requests: [MyRequest] = []
    @State private var mapCenter = CLLocationCoordinate2D(latitude: 34.012, longitude: -118.472)

    /// One region for the whole app — tabs swap the card, never the map.
    /// Concrete values (not MapCameraPosition) so every tab's map can
    /// re-seed itself to the exact same frame on appear.
    @State private var mapRegion = MKCoordinateRegion(
        center: .init(latitude: 34.012, longitude: -118.472),
        span: .init(latitudeDelta: 0.09, longitudeDelta: 0.09)
    )

    @State private var selectedCourt: Court?
    @State private var selectedListing: MapListing?
    /// ONE card height shared by every tab's pane — tab switches keep the
    /// height and then animate it toward the new tab's target.
    @State private var paneDetent: PaneDetent = .mid
    /// Where closing the Create card returns to.
    @State private var lastCardTab: AppTab = .explore
    @State private var showConnections = false
    @State private var createPrefillCourt: Court?
    /// nil = the create card is on its intent chooser (medium height);
    /// set = the summary composer for that intent (tall, bar hidden).
    @State private var createIntent: CreateIntent?
    /// One draft per intent, preserved across close/reopen. Prefill
    /// refreshes anything stale (dates) when the flow reopens.
    @State private var drafts: [CreateIntent: ListingDraft] = [:]
    /// Set before switching to the create tab to land directly in the
    /// composer for that intent (dashboard CTAs) — the tab onChange
    /// consumes it instead of resetting to the chooser.
    @State private var pendingCreateIntent: CreateIntent?
    /// When set, the explore card shows this listing's compact preview
    /// instead of the dashboard (Best Nearby tap-through).
    @State private var exploreListingPreview: MapListing?
    /// Bumps ExploreMapLayer to re-seed its camera from mapRegion.
    @State private var mapSeedTick = 0
    /// Reverse-geocoded name for the current map area ("Santa Monica").
    @State private var areaName: String?
    @State private var showFinances = false
    @State private var error: String?

    /// Flighty-style over-drag choreography: pulling the pane below its
    /// floor slides the system tab bar away with it; release brings it back.
    @State private var hideBar = false

    private func setBarHidden(_ hidden: Bool) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
            hideBar = hidden
        }
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Explore", systemImage: "map.fill", value: AppTab.explore) {
                exploreTab
                    .toolbarVisibility(hideBar ? .hidden : .visible, for: .tabBar)
            }
            Tab("Create", systemImage: "plus", value: AppTab.create) {
                createTab
                    .toolbarVisibility(
                        createIntent != nil || hideBar ? .hidden : .visible,
                        for: .tabBar)
            }
            Tab("Schedule", systemImage: "calendar", value: AppTab.myHits) {
                myHitsTab
                    .toolbarVisibility(hideBar ? .hidden : .visible, for: .tabBar)
            }
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                searchTab
            }
        }
        .tint(.blue) // selected tab is blue; content re-tints to the app accent
        .onChange(of: tab) { _, new in
            if new == .explore || new == .myHits {
                lastCardTab = new
            }
            if new == .explore { exploreListingPreview = nil }
            // Entering Create starts at the intent chooser unless a
            // dashboard CTA queued a direct jump into the composer.
            if new == .create {
                createIntent = pendingCreateIntent
                pendingCreateIntent = nil
            }
            // Defer one runloop so the new tab's card mounts at the current
            // height first, THEN visibly moves to its target.
            let target: PaneDetent? = switch new {
            case .search: .full
            case .create: createIntent != nil ? .full : .mid
            case .explore, .myHits: paneDetent == .full ? .mid : nil
            }
            if let target, target != paneDetent {
                DispatchQueue.main.async {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                        paneDetent = target
                    }
                }
            }
        }
        .task {
            await load()
            await geocodeArea()
        }
        .onChange(of: app.refreshTick) { Task { await load() } }
        .sheet(isPresented: $showFinances) { FinancesSheet() }
        .sheet(item: $selectedCourt) { court in
            CourtDetailSheet(court: court, allListings: listings) {
                selectedCourt = nil
                createPrefillCourt = court
                tab = .create
            }
            .presentationDetents([.height(340), .large])
        }
        .sheet(item: $selectedListing) { listing in
            ListingDetailSheet(listing: listing, courts: courts)
                .presentationDetents([.height(440), .large])
        }
        .sheet(isPresented: $showConnections) { ConnectionsView() }
        .alert("Something went wrong", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    // MARK: tabs

    private var exploreTab: some View {
        ZStack {
            ExploreMapLayer(
                mode: mode,
                courts: courts,
                listings: listings,
                region: $mapRegion,
                mapCenter: $mapCenter,
                seedTick: mapSeedTick,
                onSelectCourt: { selectedCourt = $0 },
                onSelectListing: { selectedListing = $0 }
            )
            .ignoresSafeArea()

            topControls

            FloatingPane(detent: $paneDetent, onOverDrag: setBarHidden) {
                if let preview = exploreListingPreview {
                    ListingPreviewCard(
                        listing: preview,
                        courts: courts,
                        onOpenDetails: { selectedListing = preview },
                        onBack: {
                            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                                exploreListingPreview = nil
                            }
                        }
                    )
                } else {
                    DashboardContent(
                        profile: app.profile,
                        memberSince: app.session?.user.createdAt,
                        hits: hits,
                        requests: requests,
                        connections: connections,
                        listings: listings,
                        courts: courts,
                        mapCenter: mapCenter,
                        areaName: areaName,
                        onOpenMyHits: { tab = .myHits },
                        onOpenConnections: { showConnections = true },
                        onSelectNearby: { openNearbyPreview($0) },
                        onSeeMap: {
                            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                                paneDetent = .peek
                            }
                        },
                        onPostAvailability: { openCreate(.play) },
                        onRebook: { openCreate($0) },
                        onOpenFinances: { showFinances = true }
                    )
                }
            }
        }
        .tint(Theme.accent)
    }

    /// Best Nearby tap-through: center the marker and swap the home
    /// sheet for the listing's compact preview.
    private func openNearbyPreview(_ listing: MapListing) {
        if let coordinate = listing.coordinate {
            // Bias the center south so the marker sits in the map area
            // that stays visible above the preview card.
            mapRegion = MKCoordinateRegion(
                center: .init(latitude: coordinate.latitude - 0.008,
                              longitude: coordinate.longitude),
                span: .init(latitudeDelta: 0.035, longitudeDelta: 0.035))
            mapSeedTick += 1
        }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            exploreListingPreview = listing
            if paneDetent == .full { paneDetent = .mid }
        }
    }

    /// Dashboard CTAs jump straight into the composer for an intent.
    private func openCreate(_ intent: CreateIntent) {
        drafts[intent] = .prefilled(
            intent: intent,
            previous: drafts[intent],
            court: nil,
            center: mapCenter,
            profile: app.profile
        )
        pendingCreateIntent = intent
        tab = .create
    }

    private func geocodeArea() async {
        guard areaName == nil else { return }
        let location = CLLocation(latitude: mapCenter.latitude, longitude: mapCenter.longitude)
        if let request = MKReverseGeocodingRequest(location: location),
           let item = try? await request.mapItems.first {
            areaName = item.addressRepresentations?.cityWithContext(.automatic)
        }
    }

    /// Create is a real destination: same map, ONE card. The card asks
    /// what to set up first (medium height, bar visible), then grows
    /// into the tall summary composer (bar hidden, height locked) —
    /// never straight into a long form, never a nested sheet.
    private var createTab: some View {
        ZStack {
            ExploreMapLayer(
                mode: .available,
                courts: courts,
                listings: listings,
                region: $mapRegion,
                mapCenter: $mapCenter,
                onSelectCourt: { selectedCourt = $0 },
                onSelectListing: { selectedListing = $0 }
            )
            .ignoresSafeArea()

            FloatingPane(detent: $paneDetent,
                         tall: createIntent != nil,
                         locked: createIntent != nil,
                         fitted: createIntent != nil,
                         onOverDrag: setBarHidden) {
                if let intent = createIntent {
                    CreateComposerView(
                        draft: draftBinding(intent),
                        courts: courts,
                        matchingProviderCount: matchingProviderCount,
                        onBack: {
                            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                                createIntent = nil
                                paneDetent = .mid
                            }
                        },
                        onViewOnMap: { listingId, coordinate in
                            if let coordinate {
                                mapRegion = MKCoordinateRegion(
                                    center: coordinate,
                                    span: .init(latitudeDelta: 0.05, longitudeDelta: 0.05))
                            }
                            closeCreate(to: .explore)
                            if let listingId {
                                Task {
                                    await load()
                                    if let l = listings.first(where: { $0.id == listingId }) {
                                        selectedListing = l
                                    }
                                }
                            }
                        },
                        onDone: { closeCreate() },
                        onViewRequest: { closeCreate(to: .myHits) }
                    )
                } else {
                    CreateChooserCard { intent in
                        startCreate(intent)
                    }
                }
            }
        }
        .tint(Theme.accent)
    }

    /// Distinct real providers (coach/paid-hit listings by others) —
    /// backs the service-request success copy. Never fabricated.
    private var matchingProviderCount: Int {
        let providers = listings
            .filter { $0.ownerId != app.profile?.id && ($0.type == .lesson || $0.type == .paidHit) }
            .map(\.ownerId)
        return Set(providers).count
    }

    private func draftBinding(_ intent: CreateIntent) -> Binding<ListingDraft> {
        Binding(
            get: {
                drafts[intent] ?? .defaults(
                    intent: intent, center: mapCenter, profile: app.profile, now: .now)
            },
            set: { drafts[intent] = $0 }
        )
    }

    private func startCreate(_ intent: CreateIntent) {
        drafts[intent] = .prefilled(
            intent: intent,
            previous: drafts[intent],
            court: createPrefillCourt,
            center: mapCenter,
            profile: app.profile
        )
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
            createIntent = intent
            paneDetent = .full
        }
    }

    private func closeCreate(to target: AppTab? = nil) {
        createPrefillCourt = nil
        createIntent = nil
        tab = target ?? lastCardTab
    }

    private var myHitsTab: some View {
        ZStack {
            ExploreMapLayer(
                mode: .available,
                courts: courts,
                listings: listings,
                region: $mapRegion,
                mapCenter: $mapCenter,
                onSelectCourt: { selectedCourt = $0 },
                onSelectListing: { selectedListing = $0 }
            )
            .ignoresSafeArea()

            FloatingPane(detent: $paneDetent, tall: true, onOverDrag: setBarHidden) {
                MyHitsContent(
                    embedded: true,
                    onCreate: { tab = .create },
                    onSearch: { tab = .search }
                )
            }
        }
        .tint(Theme.accent)
    }

    /// Search: an immersive, near-full-height card over the dimmed map.
    /// The tab bar sits behind it while search is open; × exits.
    private var searchTab: some View {
        ZStack {
            ExploreMapLayer(
                mode: .available,
                courts: courts,
                listings: listings,
                region: $mapRegion,
                mapCenter: $mapCenter,
                onSelectCourt: { selectedCourt = $0 },
                onSelectListing: { selectedListing = $0 }
            )
            .ignoresSafeArea()

            Color.black.opacity(0.12)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            FloatingPane(detent: $paneDetent, tall: true, onOverDrag: setBarHidden) {
                SearchCard(
                    courts: courts,
                    listings: listings,
                    onCourt: { tab = .explore; selectedCourt = $0 },
                    onListing: { tab = .explore; selectedListing = $0 },
                    onClose: { tab = lastCardTab },
                    onPostRequest: { tab = .create }
                )
            }
        }
        .tint(Theme.accent)
    }

    private var topControls: some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    withAnimation(.snappy) {
                        mode = mode == .available ? .courts : .available
                    }
                } label: {
                    Image(systemName: mode == .available ? "sportscourt.fill" : "tennisball.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .glass(in: Circle())
                }
                .accessibilityLabel(mode == .available ? "Show courts" : "Show available sessions")
            }
            .padding(.horizontal, 16)
            Spacer()
        }
    }

    private func load() async {
        do {
            async let c = Api.courts()
            async let l = Api.mapListings()
            async let k = Api.connections()
            async let h = Api.myHits()
            async let r = Api.myRequests()
            courts = try await c
            listings = try await l
            connections = try await k
            hits = try await h
            requests = try await r
        } catch {
            self.error = friendlyError(error)
        }
    }
}

// MARK: - Profile avatar menu (in card headers)

/// Plain silhouette avatar; tapping opens the native menu with the
/// three account actions.
struct ProfileAvatarMenu: View {
    @State private var showProfile = false
    @State private var showFinances = false
    @State private var showSettings = false

    var body: some View {
        Menu {
            Button { showProfile = true } label: {
                Label("Edit Profile", systemImage: "person.crop.circle")
            }
            Button { showFinances = true } label: {
                Label("Manage Finances", systemImage: "creditcard")
            }
            Button { showSettings = true } label: {
                Label("Settings", systemImage: "gearshape")
            }
        } label: {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 41))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color(.systemGray3))
        }
        .menuOrder(.fixed)
        .sheet(isPresented: $showProfile) { ProfileView() }
        .sheet(isPresented: $showFinances) { FinancesSheet() }
        .sheet(isPresented: $showSettings) { SettingsSheet() }
    }
}

struct FinancesSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Image(systemName: "banknote")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(Color(.tertiaryLabel))
                    .padding(.bottom, 6)
                Text("No earnings yet")
                    .font(.title3.weight(.semibold))
                Text("Payouts unlock when paid sessions go live.")
                    .font(.subheadline)
                    .foregroundStyle(Color(.secondaryLabel))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Manage Finances")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.accent)
    }
}

struct SettingsSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Version") { Text("0.1.0") }
                }
                Section {
                    Button("Sign out", role: .destructive) {
                        Task { await app.signOut() }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.accent)
    }
}

// MARK: - Liquid glass helper

extension View {
    @ViewBuilder
    func glass<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }
}

// MARK: - In-content pane (the Flighty panel: looks like a sheet, lives in the tab)

/// True only when the pane is at full height — content scroll views
/// disable scrolling otherwise so drags resize the pane instead.
private struct PanelExpandedKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var panelExpanded: Bool {
        get { self[PanelExpandedKey.self] }
        set { self[PanelExpandedKey.self] = newValue }
    }
}

/// Live height beyond the mid detent (0 at/below mid) — lets content
/// parallax against the card as it's dragged toward full.
private struct PaneOvershootKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

/// Live drop below the mid detent (0 at/above mid) — lets content fade
/// decorations out as the card is pushed down toward peek.
private struct PaneUndershootKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var paneOvershoot: CGFloat {
        get { self[PaneOvershootKey.self] }
        set { self[PaneOvershootKey.self] = newValue }
    }
    var paneUndershoot: CGFloat {
        get { self[PaneUndershootKey.self] }
        set { self[PaneUndershootKey.self] = newValue }
    }
}

/// A pane styled to the iOS 26 floating-card sheet spec: inset from the
/// screen edges, continuous corners, no grabber. Below its floor it
/// rubber-bands and reports over-drag so the shell can slide the system
/// tab bar away with the gesture (the Flighty choreography).
/// Shared across every tab's pane so the card keeps ONE height as tabs
/// switch — the new tab's card mounts at the height you left, then
/// animates to its target. No crossfade between different-sized cards.
enum PaneDetent: CaseIterable {
    case peek, mid, full
}

struct FloatingPane<Content: View>: View {
    @Binding var detent: PaneDetent
    /// Tall cards (search, create composer) rise nearly to the top.
    var tall = false
    /// Native drag indicator (search sheet spec).
    var showsGrabber = false
    /// Locked panes (create composer) keep one stable height — the
    /// resize drag is disabled while content stays interactive.
    var locked = false
    /// Fitted panes hug their content: the card is only as tall as
    /// what's inside it, bottom-anchored, no resize drag.
    var fitted = false
    var onOverDrag: (Bool) -> Void = { _ in }
    @ViewBuilder let content: Content

    private typealias Detent = PaneDetent
    @State private var drag: CGFloat = 0
    @State private var overDragging = false

    private var cardShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous)
    }

    var body: some View {
        GeometryReader { geo in
            if fitted {
                fittedCard(geo)
            } else {
                resizableCard(geo)
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private func fittedCard(_ geo: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            content
                .environment(\.panelExpanded, true)
                .environment(\.paneOvershoot, 0)
                .environment(\.paneUndershoot, 0)
        }
        .padding(.top, 14)
        .frame(maxWidth: .infinity)
        // fixedSize alone decides the height — a maxHeight frame would
        // absorb the full proposal and defeat the hug.
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(.systemBackground), in: cardShape)
        .clipShape(cardShape)
        .shadow(color: .black.opacity(0.13), radius: 16, y: -3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    private func resizableCard(_ geo: GeometryProxy) -> some View {
        Group {
            let heights: [Detent: CGFloat] = [
                .peek: 224,
                .mid: geo.size.height * 0.56,
                // tall: to the top of the page, status bar excluded
                .full: geo.size.height - (tall ? 2 : 64),
            ]
            let peekH = heights[.peek] ?? 224
            let fullH = heights[.full] ?? 600
            let midH = heights[.mid] ?? 300
            let target = heights[detent] ?? 300
            let raw = target - drag
            // Rubber-band below the floor instead of shrinking further.
            let h = raw >= peekH
                ? min(raw, geo.size.height - (tall ? 2 : 56))
                : peekH - (peekH - raw) * 0.35
            // Native-sheet side gaps at rest that dissolve to full width
            // as the card is pulled toward full height.
            let progress = fullH > midH ? max(0, min(1, (h - midH) / (fullH - midH))) : 1
            let sideInset = 9 * (1 - progress)

            // Grounded card: full width, extends under the floating system
            // bar to the screen bottom — the glass bar reads as part of the
            // card rather than a separate layer below it.
            VStack(spacing: 0) {
                if showsGrabber {
                    Capsule()
                        .fill(Color(.tertiaryLabel))
                        .frame(width: 36, height: 5)
                        .padding(.top, 9)
                        .padding(.bottom, 13)
                }
                content
                    .environment(\.panelExpanded, detent == .full)
                    .environment(\.paneOvershoot, max(0, h - (heights[.mid] ?? h)))
                    .environment(\.paneUndershoot, max(0, (heights[.mid] ?? h) - h))
            }
                .padding(.top, showsGrabber ? 0 : 14)
                .frame(maxWidth: .infinity)
                .frame(height: h, alignment: .top)
                .background(
                    Color(.systemBackground),
                    in: UnevenRoundedRectangle(
                        topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous)
                )
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous)
                )
                .shadow(color: .black.opacity(0.13), radius: 16, y: -3)
                .padding(.horizontal, sideInset)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .gesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { value in
                            drag = value.translation.height
                            let over = (target - drag) < peekH - 24
                            if over != overDragging {
                                overDragging = over
                                onOverDrag(over)
                            }
                        }
                        .onEnded { value in
                            let projected = target - value.translation.height
                                - value.predictedEndTranslation.height * 0.25
                            detent = Detent.allCases.min {
                                abs((heights[$0] ?? 0) - projected) < abs((heights[$1] ?? 0) - projected)
                            } ?? .mid
                            drag = 0
                            if overDragging {
                                overDragging = false
                                onOverDrag(false)
                            }
                        },
                    including: locked ? .subviews : .all
                )
                .animation(.spring(response: 0.42, dampingFraction: 0.86), value: detent)
                .animation(.spring(response: 0.42, dampingFraction: 0.86), value: tall)
                .animation(.interactiveSpring(response: 0.15, dampingFraction: 0.9), value: drag)
        }
    }
}

// MARK: - Dashboard (Explore pane content)

/// The live overview: what needs attention, who's nearby, what's next.
/// Flat sections on the white sheet — small-caps labels, faint
/// separators, at most ONE glass CTA on screen at a time.
struct DashboardContent: View {
    let profile: Profile?
    let memberSince: Date?
    let hits: [MyHit]
    let requests: [MyRequest]
    let connections: [Connection]
    let listings: [MapListing]
    let courts: [Court]
    let mapCenter: CLLocationCoordinate2D
    let areaName: String?
    let onOpenMyHits: () -> Void
    let onOpenConnections: () -> Void
    let onSelectNearby: (MapListing) -> Void
    let onSeeMap: () -> Void
    let onPostAvailability: () -> Void
    let onRebook: (CreateIntent) -> Void
    let onOpenFinances: () -> Void

    @Environment(\.panelExpanded) private var panelExpanded

    // MARK: derived state

    private var firstName: String {
        (profile?.displayName ?? "there").split(separator: " ").first.map(String.init) ?? "there"
    }

    /// Completed paid sessions as the provider — the honest "available".
    private var earnedCents: Int {
        hits.filter { $0.status == .completed && $0.myRole == "owner" }
            .compactMap(\.priceCents).reduce(0, +)
    }
    /// Booked-but-not-played paid sessions — the honest "pending".
    private var pendingCents: Int {
        hits.filter { $0.status == .confirmed && $0.myRole == "owner" && $0.startAt > .now }
            .compactMap(\.priceCents).reduce(0, +)
    }

    private var actionRequest: MyRequest? {
        requests.first { $0.isIncoming && $0.isMyTurn } ?? requests.first { $0.isIncoming }
    }
    private var upNext: MyHit? {
        hits.filter { $0.status == .confirmed && $0.startAt > .now }
            .min { $0.startAt < $1.startAt }
    }

    private func distanceMiles(_ l: MapListing) -> Double? {
        guard let c = l.coordinate else { return nil }
        return CLLocation(latitude: c.latitude, longitude: c.longitude)
            .distance(from: CLLocation(latitude: mapCenter.latitude, longitude: mapCenter.longitude)) / 1609.34
    }
    private func isSimilarLevel(_ l: MapListing) -> Bool {
        guard let mine = profile?.ntrp, let theirs = l.ownerNtrp else { return false }
        return abs(mine - theirs) <= 0.5
    }
    /// Others' upcoming listings, strongest first: level fit, then
    /// distance, then soonness.
    private var bestNearby: [MapListing] {
        listings
            .filter { $0.ownerId != profile?.id && $0.windowEnd > .now }
            .sorted { score($0) < score($1) }
    }
    private func score(_ l: MapListing) -> Double {
        let levelGap: Double = if let mine = profile?.ntrp, let theirs = l.ownerNtrp {
            abs(mine - theirs)
        } else { 1.0 }
        let miles = distanceMiles(l) ?? 8
        let hoursAway = max(0, l.windowStart.timeIntervalSinceNow / 3600)
        return levelGap * 2 + miles * 0.3 + hoursAway * 0.02
    }

    private var myActiveListing: MapListing? {
        listings
            .filter { $0.ownerId == profile?.id && $0.windowEnd > .now }
            .min { $0.windowStart < $1.windowStart }
    }
    private var myListingRequestCount: Int {
        guard let l = myActiveListing else { return 0 }
        return requests.filter { $0.isIncoming && $0.listingId == l.id }.count
    }
    /// Compatible free-hit posters overlapping my listing's level band.
    private var myListingMatchCount: Int {
        guard let mine = myActiveListing else { return 0 }
        return bestNearby.filter { other in
            guard other.type == mine.type else { return false }
            let lo = mine.levelMin ?? 1.0, hi = mine.levelMax ?? 7.0
            guard let theirs = other.ownerNtrp else { return true }
            return theirs >= lo - 0.01 && theirs <= hi + 0.01
        }.count
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case ..<12: "Good morning"
        case ..<17: "Good afternoon"
        default: "Good evening"
        }
    }
    private var area: String { areaName ?? "you" }
    /// The support line surfaces the most useful live fact, never the date.
    private var headerLine: String {
        if let r = actionRequest {
            return "\(r.otherName.split(separator: " ").first.map(String.init) ?? r.otherName)’s request is waiting on you"
        }
        if let next = upNext {
            let day = Calendar.current.isDateInToday(next.startAt)
                ? "today" : next.startAt.formatted(.dateTime.weekday(.wide)).lowercased()
            return "You’re on court \(day) at \(next.startAt.formatted(date: .omitted, time: .shortened))"
        }
        let matches = bestNearby.count
        if matches > 0 {
            return "\(matches) strong match\(matches == 1 ? "" : "es") near \(area) today"
        }
        if let live = myActiveListing {
            return "You’re live until \(live.windowEnd.formatted(date: .omitted, time: .shortened))"
        }
        return "Find your next session near \(area)"
    }

    // MARK: body

    var body: some View {
        // One glass CTA max: the passport's zero state carries its own
        // CTA and claims the slot; otherwise first empty section wins.
        let hasEarnings = earnedCents > 0 || pendingCents > 0
        let hasRecord = hits.contains { $0.status == .completed }
        let nearbyTop = Array(bestNearby.prefix(3))
        let nearbyCTA = nearbyTop.isEmpty && hasRecord
        let availabilityCTA = myActiveListing == nil && !nearbyTop.isEmpty && hasRecord

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.bottom, 18)

                // No meaningful earnings -> the Passport replaces the dead
                // empty-earnings state as the top module. Providers with
                // real money keep Earnings first; the Passport moves lower.
                if hasEarnings {
                    earningsSection
                    sectionGap
                } else {
                    passportSection
                    Spacer().frame(height: 26)
                }

                if actionRequest != nil || upNext != nil {
                    prioritySection
                    sectionGap
                }

                nearbySection(nearbyTop, withCTA: nearbyCTA)
                sectionGap

                availabilitySection(withCTA: availabilityCTA)

                if hasEarnings {
                    Spacer().frame(height: 26)
                    passportSection
                }

                if !connections.isEmpty {
                    if hasEarnings {
                        Spacer().frame(height: 26)
                    } else {
                        sectionGap
                    }
                    playAgainSection
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
        }
        .contentMargins(.bottom, 96, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollDisabled(!panelExpanded)
    }

    private var passportSection: some View {
        PassportSection(
            profile: profile,
            hits: hits,
            courts: courts,
            memberSince: memberSince,
            onFindSomeone: onPostAvailability
        )
    }

    private var sectionGap: some View {
        Divider().opacity(0.6).padding(.vertical, 17)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color(.secondaryLabel))
            .kerning(0.5)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center) {
                Text("\(greeting), \(firstName)")
                    .font(.system(size: 27, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer()
                ProfileAvatarMenu()
            }
            Text(headerLine)
                .font(.subheadline)
                .foregroundStyle(Color(.secondaryLabel))
        }
    }

    // MARK: earnings

    /// Only rendered when real money exists — the empty earnings
    /// state is the Passport's job now.
    private var earningsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            sectionLabel("EARNINGS")
            Button(action: onOpenFinances) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(earnedCents.asPrice) available")
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text(pendingCents > 0
                         ? "\(pendingCents.asPrice) pending · Payouts arrive after launch"
                         : "Payouts arrive after launch")
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button("Withdraw", action: onOpenFinances)
                .font(.subheadline.weight(.semibold))
                .tint(Theme.accent)
                .padding(.top, 2)
        }
    }

    // MARK: priority

    @ViewBuilder
    private var prioritySection: some View {
        if let r = actionRequest {
            Button(action: onOpenMyHits) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("\(r.otherName.split(separator: " ").first.map(String.init) ?? r.otherName) wants to play")
                        .font(.title3.bold())
                        .foregroundStyle(.primary)
                    Text("\(r.listingType.label) · \(dayWord(r.proposedStart)) at \(r.proposedStart.formatted(date: .omitted, time: .shortened))")
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                    Text([r.proposedCourtName,
                          similarLevelWord(r.otherNtrp)].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                    Text("View request")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.top, 5)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else if let next = upNext {
            Button(action: onOpenMyHits) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Next up")
                        .font(.title3.bold())
                        .foregroundStyle(.primary)
                    Text("\(next.type == .lesson ? "Lesson" : "Hit") with \(next.otherName.split(separator: " ").first.map(String.init) ?? next.otherName)")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    Text("\(dayWord(next.startAt)) · \(next.startAt.formatted(date: .omitted, time: .shortened)) · \(next.courtName)")
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                    Text("View session")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.top, 5)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func dayWord(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "Today" }
        if Calendar.current.isDateInTomorrow(d) { return "Tomorrow" }
        return d.formatted(.dateTime.weekday(.abbreviated))
    }
    private func similarLevelWord(_ ntrp: Double?) -> String? {
        guard let mine = profile?.ntrp, let ntrp else { return nil }
        return abs(mine - ntrp) <= 0.5 ? "Similar level" : nil
    }

    // MARK: best nearby

    @ViewBuilder
    private func nearbySection(_ top: [MapListing], withCTA: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                sectionLabel("BEST NEARBY")
                Spacer()
                if !top.isEmpty {
                    Button("See map", action: onSeeMap)
                        .font(.subheadline)
                        .tint(Theme.accent)
                }
            }
            .padding(.bottom, 4)

            if top.isEmpty {
                Text("Nothing exact nearby yet")
                    .font(.body.weight(.semibold))
                Text("Post your availability and we’ll notify you when a good match appears.")
                    .font(.subheadline)
                    .foregroundStyle(Color(.secondaryLabel))
                    .padding(.top, 3)
                if withCTA {
                    GlassCTA(title: "Post availability", action: onPostAvailability)
                        .padding(.top, 9)
                }
            } else {
                ForEach(top) { l in
                    nearbyRow(l)
                    if l.id != top.last?.id {
                        Divider().opacity(0.6).padding(.leading, 56)
                    }
                }
            }
        }
    }

    private func nearbyRow(_ l: MapListing) -> some View {
        Button { onSelectNearby(l) } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(Theme.accent.opacity(0.14))
                    .frame(width: 44, height: 44)
                    .overlay(
                        Text(String(l.ownerName.prefix(1)))
                            .font(.headline)
                            .foregroundStyle(Theme.accent)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(l.ownerName) · \(l.type == .lesson ? "Coach" : (l.ownerNtrp?.asNtrp ?? "—"))")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("\(friendlyType(l.type)) · \(dayWord(l.windowStart)), \(l.windowStart.formatted(date: .omitted, time: .shortened))–\(l.windowEnd.formatted(date: .omitted, time: .shortened))")
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                        .lineLimit(1)
                    Text(nearbyMetaLine(l))
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(.tertiaryLabel))
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func friendlyType(_ t: ListingType) -> String {
        switch t {
        case .freeHit: "Free hit"
        case .paidHit: "Paid hit"
        case .lesson: "Private lesson"
        }
    }
    private func nearbyMetaLine(_ l: MapListing) -> String {
        var parts: [String] = []
        if let p = l.priceCents { parts.append(p.asPrice) }
        if let mi = distanceMiles(l) { parts.append(String(format: "%.1f mi", mi)) }
        if isSimilarLevel(l) { parts.append("Similar level") }
        return parts.isEmpty ? friendlyType(l.type) : parts.joined(separator: " · ")
    }

    // MARK: availability

    @ViewBuilder
    private func availabilitySection(withCTA: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            sectionLabel("YOUR AVAILABILITY")
            if let mine = myActiveListing {
                Button(action: onOpenMyHits) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(friendlyType(mine.type)) · \(liveLine(mine))")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(availabilityPlaceLine(mine))
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                        if myListingMatchCount > 0 || myListingRequestCount > 0 {
                            Text([
                                myListingMatchCount > 0
                                    ? "\(myListingMatchCount) match\(myListingMatchCount == 1 ? "" : "es")" : nil,
                                myListingRequestCount > 0
                                    ? "\(myListingRequestCount) request\(myListingRequestCount == 1 ? "" : "s")" : nil,
                            ].compactMap { $0 }.joined(separator: " · "))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Text("You’re not visible yet")
                    .font(.body.weight(.semibold))
                Text("Post a time window and appear to matching players nearby.")
                    .font(.subheadline)
                    .foregroundStyle(Color(.secondaryLabel))
                if withCTA {
                    GlassCTA(title: "Post availability", action: onPostAvailability)
                        .padding(.top, 6)
                } else {
                    Button("Post availability", action: onPostAvailability)
                        .font(.subheadline.weight(.semibold))
                        .tint(Theme.accent)
                        .padding(.top, 2)
                }
            }
        }
    }

    private func liveLine(_ l: MapListing) -> String {
        let end = l.windowEnd.formatted(date: .omitted, time: .shortened)
        if l.windowStart <= .now {
            return "Live until \(end)"
        }
        return "\(dayWord(l.windowStart)) \(l.windowStart.formatted(date: .omitted, time: .shortened))–\(end)"
    }
    private func availabilityPlaceLine(_ l: MapListing) -> String {
        var parts: [String] = []
        parts.append(l.courtName ?? areaName ?? "Nearby area")
        if let lo = l.levelMin, let hi = l.levelMax {
            parts.append("Players rated \(lo.asNtrp)–\(hi.asNtrp)")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: play again

    private var playAgainSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                sectionLabel("PLAY AGAIN")
                Spacer()
                Button("See all", action: onOpenConnections)
                    .font(.subheadline)
                    .tint(Theme.accent)
            }
            .padding(.bottom, 4)

            ForEach(connections.prefix(3)) { c in
                let coachLike = c.sessionTypes.contains(.lesson) || c.sessionTypes.contains(.paidHit)
                HStack(spacing: 12) {
                    Button(action: onOpenConnections) {
                        HStack(spacing: 12) {
                            Circle()
                                .fill(Theme.accent.opacity(0.14))
                                .frame(width: 44, height: 44)
                                .overlay(
                                    Text(String(c.displayName.prefix(1)))
                                        .font(.headline)
                                        .foregroundStyle(Theme.accent)
                                )
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(c.displayName.split(separator: " ").first.map(String.init) ?? c.displayName) · \(c.sessionTypes.contains(.lesson) ? "Coach" : (c.ntrp?.asNtrp ?? "—"))")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(c.completedSessions > 1
                                     ? "\(c.completedSessions) sessions together"
                                     : "Last played \(c.lastSessionAt.formatted(.relative(presentation: .named)))")
                                    .font(.subheadline)
                                    .foregroundStyle(Color(.secondaryLabel))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button(coachLike ? "Book again" : "Play again") {
                        onRebook(coachLike ? .findCoach : .play)
                    }
                    .font(.subheadline.weight(.semibold))
                    .tint(Theme.accent)
                }
                .padding(.vertical, 10)
                if c.id != connections.prefix(3).last?.id {
                    Divider().opacity(0.6).padding(.leading, 56)
                }
            }
        }
    }
}

/// Restrained Liquid Glass capsule for the single dashboard CTA.
struct GlassCTA: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 18)
                .frame(height: 40)
                .glass(in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Compact listing preview (replaces the home sheet on tap)

struct ListingPreviewCard: View {
    let listing: MapListing
    let courts: [Court]
    let onOpenDetails: () -> Void
    let onBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Button(action: onBack) {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to overview")
                VStack(alignment: .leading, spacing: 4) {
                    Text(listing.ownerName)
                        .font(.title3.bold())
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        TypeBadge(type: listing.type)
                            .fixedSize()
                        if let ntrp = listing.ownerNtrp {
                            Text("NTRP \(ntrp.asNtrp)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color(.secondaryLabel))
                        }
                    }
                }
                Spacer(minLength: 8)
                Text(priceLabel(type: listing.type, priceCents: listing.priceCents))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
            }

            VStack(alignment: .leading, spacing: 7) {
                Label {
                    Text("\(listing.windowStart.formatted(.dateTime.weekday(.wide).hour().minute())) – \(listing.windowEnd.formatted(date: .omitted, time: .shortened))")
                } icon: {
                    Image(systemName: "clock")
                }
                Label {
                    Text(placeLine)
                } icon: {
                    Image(systemName: "mappin.and.ellipse")
                }
                if let lo = listing.levelMin, let hi = listing.levelMax {
                    Label {
                        Text("Players rated \(lo.asNtrp)–\(hi.asNtrp)")
                    } icon: {
                        Image(systemName: "figure.tennis")
                    }
                }
            }
            .font(.subheadline)
            .foregroundStyle(Color(.secondaryLabel))
            .padding(.top, 16)

            if let d = listing.description {
                Text(d)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .padding(.top, 12)
            }

            Button(action: onOpenDetails) {
                Text("View full listing")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(.top, 18)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
    }

    private var placeLine: String {
        if let name = listing.courtName { return name }
        if let r = listing.areaRadiusM {
            return "Flexible area · ~\(String(format: "%.0f", Double(r) / 1609.34)) mi radius"
        }
        return "Flexible area"
    }
}

// MARK: - Search card (immersive search destination, Flighty-style)

enum BrowseScope {
    case players, coaches, courts, match
}

struct SearchCard: View {
    let courts: [Court]
    let listings: [MapListing]
    let onCourt: (Court) -> Void
    let onListing: (MapListing) -> Void
    let onClose: () -> Void
    let onPostRequest: () -> Void

    @State private var query = ""
    @State private var scope: BrowseScope?
    @FocusState private var focused: Bool
    @State private var placeholderIndex = 0

    private static let placeholders = [
        "4.0 player near Santa Monica tonight",
        "Tennis coach for beginner",
        "Public courts in Venice",
        "Hitting partner tomorrow morning",
    ]

    // MARK: matching

    private var matchedListings: [MapListing] {
        let base = scope == .coaches ? listings.filter { $0.type == .lesson } : listings
        guard !query.isEmpty else { return base }
        return base.filter {
            $0.ownerName.localizedCaseInsensitiveContains(query)
            || ($0.courtName ?? "").localizedCaseInsensitiveContains(query)
            || ($0.description ?? "").localizedCaseInsensitiveContains(query)
        }
    }
    /// One row per player (their soonest listing carries the tap-through).
    private var matchedPlayers: [MapListing] {
        var seen = Set<UUID>()
        return matchedListings.filter { seen.insert($0.ownerId).inserted }
    }
    private var matchedCourts: [Court] {
        guard !query.isEmpty else { return courts }
        return courts.filter {
            $0.name.localizedCaseInsensitiveContains(query)
            || ($0.address ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    private var nothingFound: Bool {
        matchedPlayers.isEmpty && matchedListings.isEmpty && matchedCourts.isEmpty
    }

    // MARK: per-scope header copy (fades between states)

    private var headerTitle: String {
        switch scope {
        case nil: "Find a session"
        case .players: "Find a player"
        case .coaches: "Find a coach"
        case .courts: "Find a venue"
        case .match: "Describe"
        }
    }
    private var headerMetadata: String {
        switch scope {
        case nil: "Search people, describe a session"
        case .players: "Search players near you"
        case .coaches: "Search coaches near you"
        case .courts: "Search courts and venues near you"
        case .match: "Describe an ideal session"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 5)

            if !(scope == nil && !query.isEmpty) {
                Text(headerMetadata)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color(.secondaryLabel))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .id("meta-\(headerMetadata)")
                    .transition(.opacity)
                    .padding(.horizontal, 24)
                    .padding(.top, -7)
            }

            searchField
                .padding(.horizontal, 16)
                .padding(.top, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let scope {
                        scopedBlock(scope)
                            .padding(.top, 10)
                    } else if !query.isEmpty {
                        if nothingFound {
                            noResults
                                .padding(.top, 56)
                        } else {
                            results
                        }
                    } else {
                        browseBy
                            .padding(.top, 24)
                        suggestionsBlock
                            .padding(.top, 26)
                    }
                }
                .padding(.horizontal, 24)
            }
            .contentMargins(.bottom, 96, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .animation(.easeInOut(duration: 0.2), value: scope)
        .onAppear {
            // Re-entering search always starts at the general page.
            scope = nil
            query = ""
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.2))
                if query.isEmpty && !focused {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        placeholderIndex = (placeholderIndex + 1) % Self.placeholders.count
                    }
                }
            }
        }
    }

    // MARK: pieces

    private var header: some View {
        HStack(alignment: .center) {
            Text(headerTitle)
                .font(.largeTitle.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .id("title-\(headerTitle)")
                .transition(.opacity)
            Spacer()
            Button {
                focused = false
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Color(.label))
                    .frame(width: 54, height: 54)
                    .glass(in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close search")
        }
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .leading) {
                if query.isEmpty {
                    Group {
                        if focused {
                            Text("Player, coach, court, session, or anything you need")
                        } else {
                            Text(Self.placeholders[placeholderIndex])
                                .id(placeholderIndex)
                                .transition(.asymmetric(
                                    insertion: .offset(y: 5).combined(with: .opacity),
                                    removal: .offset(y: -5).combined(with: .opacity)))
                        }
                    }
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color(.placeholderText))
                    .lineLimit(1)
                    .allowsHitTesting(false)
                }
                TextField("", text: $query)
                    .font(.system(size: 17))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($focused)
            }
            if !query.isEmpty {
                Button {
                    query = ""
                    scope = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color(.tertiaryLabel))
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var browseBy: some View {
        VStack(alignment: .leading, spacing: 0) {
            browseRow(icon: "person.2", title: "Search players") { scope = .players }
            browseRow(icon: "graduationcap", title: "Get Coaching") { scope = .coaches }
            browseRow(icon: "mappin.and.ellipse", title: "Find a Venue") { scope = .courts }
            browseRow(icon: "point.topleft.down.curvedto.point.bottomright.up",
                      title: "Let us match you") { scope = .match; focused = true }
        }
    }

    private func browseRow(icon: String, title: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 21))
                    .foregroundStyle(.primary)
                    .frame(width: 30)
                Text(title)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.vertical, 14)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Below the browse rows: nearby activity if any, then the post pill.
    private var suggestionsBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !listings.isEmpty {
                sectionLabel("SUGGESTED")
                    .padding(.bottom, 2)
                ForEach(listings.prefix(3)) { l in
                    playerSuggestionRow(l)
                }
                Spacer().frame(height: 14)
            }
            postPill
        }
    }

    /// A scoped "filter" page: suggestions for that scope (live-filtered
    /// by the query) or a quiet "No suggestions" — then the post pill.
    @ViewBuilder
    private func scopedBlock(_ s: BrowseScope) -> some View {
        let isEmpty: Bool = switch s {
        case .courts: matchedCourts.isEmpty
        case .match: matchedListings.isEmpty
        case .players, .coaches: matchedPlayers.isEmpty
        }
        VStack(alignment: .leading, spacing: 0) {
            if isEmpty {
                Text("No suggestions")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color(.tertiaryLabel))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
            } else {
                sectionLabel("SUGGESTED")
                    .padding(.top, 14)
                    .padding(.bottom, 2)
                switch s {
                case .courts:
                    ForEach(matchedCourts) { courtRow($0) }
                case .match:
                    ForEach(matchedListings.prefix(5)) { playerSuggestionRow($0) }
                case .players, .coaches:
                    ForEach(matchedPlayers) { playerSuggestionRow($0) }
                }
                Spacer().frame(height: 14)
            }
            postPill
        }
    }

    private func playerSuggestionRow(_ l: MapListing) -> some View {
        resultRow(
            avatarInitial: String(l.ownerName.prefix(1)),
            title: l.ownerName,
            meta1: "NTRP \(l.ownerNtrp?.asNtrp ?? "—") · \(l.courtName ?? "Flexible area")",
            meta2: "Available \(l.windowStart.formatted(date: .omitted, time: .shortened))–\(l.windowEnd.formatted(date: .omitted, time: .shortened))",
            price: l.priceCents,
            type: l.type
        ) { onListing(l) }
    }

    private var postPill: some View {
        Button(action: onPostRequest) {
            Text("Post your availability")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(.blue, in: Capsule())
        }
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !matchedPlayers.isEmpty {
                sectionLabel(scope == .coaches ? "COACHES" : "BEST MATCHES")
                    .padding(.top, 26)
                    .padding(.bottom, 2)
                ForEach(matchedPlayers) { l in
                    resultRow(
                        avatarInitial: String(l.ownerName.prefix(1)),
                        title: l.ownerName,
                        meta1: "NTRP \(l.ownerNtrp?.asNtrp ?? "—") · \(l.courtName ?? "Flexible area")",
                        meta2: "Available \(l.windowStart.formatted(date: .omitted, time: .shortened))–\(l.windowEnd.formatted(date: .omitted, time: .shortened))",
                        price: l.priceCents,
                        type: l.type
                    ) { onListing(l) }
                    if l.id != matchedPlayers.last?.id { resultDivider }
                }
            }
            if !matchedListings.isEmpty {
                sectionLabel("OPEN SESSIONS")
                    .padding(.top, 26)
                    .padding(.bottom, 2)
                ForEach(matchedListings) { l in
                    resultRow(
                        avatarInitial: String(l.ownerName.prefix(1)),
                        title: l.description ?? "\(l.type.label) with \(l.ownerName)",
                        meta1: "\(l.windowStart.formatted(.dateTime.weekday(.wide).hour().minute())) · \(l.courtName ?? "Flexible area")",
                        meta2: levelLine(l),
                        price: l.priceCents,
                        type: l.type
                    ) { onListing(l) }
                    if l.id != matchedListings.last?.id { resultDivider }
                }
            }
            if !matchedCourts.isEmpty {
                sectionLabel("COURTS NEARBY")
                    .padding(.top, 26)
                    .padding(.bottom, 2)
                ForEach(matchedCourts) { c in
                    courtRow(c)
                    if c.id != matchedCourts.last?.id { resultDivider }
                }
            }
        }
    }

    private func levelLine(_ l: MapListing) -> String {
        var parts: [String] = []
        if let lo = l.levelMin, let hi = l.levelMax { parts.append("NTRP \(lo.asNtrp)–\(hi.asNtrp)") }
        parts.append(l.priceCents == nil && l.type == .freeHit ? "Free" : l.type.label)
        return parts.joined(separator: " · ")
    }

    private func resultRow(avatarInitial: String, title: String, meta1: String,
                           meta2: String?, price: Int?, type: ListingType = .freeHit,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Circle()
                    .fill(Theme.accent.opacity(0.15))
                    .frame(width: 44, height: 44)
                    .overlay(
                        Text(avatarInitial)
                            .font(.headline)
                            .foregroundStyle(Theme.accent)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(meta1)
                        .font(.subheadline)
                        .foregroundStyle(Color(.tertiaryLabel))
                        .lineLimit(1)
                    if let meta2 {
                        Text(meta2)
                            .font(.subheadline)
                            .foregroundStyle(Color(.tertiaryLabel))
                            .lineLimit(1)
                    }
                }
                Spacer()
                if let price {
                    Text(price.asPrice)
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                } else {
                    Text(type == .freeHit ? "Free" : "Quote")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(.secondaryLabel))
                }
                chevron
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func courtRow(_ c: Court) -> some View {
        Button { onCourt(c) } label: {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(.systemIndigo).opacity(0.15))
                    .frame(width: 44, height: 44)
                    .overlay(
                        Image(systemName: "sportscourt.fill")
                            .foregroundStyle(Color(.systemIndigo))
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(c.address ?? "Court")
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                        .lineLimit(1)
                    if c.activeListingCount > 0 {
                        Text("\(c.activeListingCount) open session\(c.activeListingCount == 1 ? "" : "s")")
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                    }
                }
                Spacer()
                chevron
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var noResults: some View {
        VStack(spacing: 8) {
            Image(systemName: "circle.dashed")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(Color(.tertiaryLabel))
                .padding(.bottom, 10)
            Text("Nothing exact nearby yet")
                .font(.title3.weight(.semibold))
            Text("Try expanding your radius, changing the time, or post what you need so nearby players and coaches can respond.")
                .font(.subheadline)
                .foregroundStyle(Color(.secondaryLabel))
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.bottom, 16)
            Button {
                onPostRequest()
            } label: {
                Text("Post an open request")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            Button("Adjust search") {
                query = ""
                scope = nil
                focused = true
            }
            .font(.body)
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color(.secondaryLabel))
            .kerning(0.5)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color(.tertiaryLabel))
    }

    private var resultDivider: some View {
        Divider().padding(.leading, 58)
    }
}
