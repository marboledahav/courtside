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
            // Defer one runloop so the new tab's card mounts at the current
            // height first, THEN visibly moves to its target.
            let target: PaneDetent? = switch new {
            case .search, .create: .full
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
        .task { await load() }
        .onChange(of: app.refreshTick) { Task { await load() } }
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
                onSelectCourt: { selectedCourt = $0 },
                onSelectListing: { selectedListing = $0 }
            )
            .ignoresSafeArea()

            topControls

            FloatingPane(detent: $paneDetent, onOverDrag: setBarHidden) {
                DashboardContent(
                    profile: app.profile,
                    hits: hits,
                    requests: requests,
                    connections: connections,
                    listings: listings,
                    onOpenMyHits: { tab = .myHits },
                    onOpenConnections: { showConnections = true },
                    onSelectListing: { selectedListing = $0 }
                )
            }
        }
        .tint(Theme.accent)
    }

    /// Create is a real destination: same map, card shows the form.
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

            FloatingPane(detent: $paneDetent, onOverDrag: setBarHidden) {
                CreateListingView(
                    courts: courts,
                    prefillCourt: createPrefillCourt,
                    areaCenter: mapCenter,
                    embedded: true,
                    onClose: {
                        createPrefillCourt = nil
                        tab = lastCardTab
                    }
                )
            }
        }
        .tint(Theme.accent)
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
    @State private var open = false
    @State private var showProfile = false
    @State private var showFinances = false
    @State private var showSettings = false

    var body: some View {
        Button { open = true } label: {
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 41))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color(.systemGray3))
        }
        .buttonStyle(.plain)
        // Anchored popover instead of Menu: guaranteed to blur in BELOW
        // the avatar, over the card — Menu picks its own direction.
        .popover(isPresented: $open, attachmentAnchor: .point(.bottom), arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 0) {
                menuRow("Edit Profile", icon: "person.crop.circle") { showProfile = true }
                Divider().padding(.leading, 50)
                menuRow("Manage Finances", icon: "creditcard") { showFinances = true }
                Divider().padding(.leading, 50)
                menuRow("Settings", icon: "gearshape") { showSettings = true }
            }
            .padding(.vertical, 5)
            .frame(width: 240)
            .presentationCompactAdaptation(.popover)
        }
        .sheet(isPresented: $showProfile) { ProfileView() }
        .sheet(isPresented: $showFinances) { FinancesSheet() }
        .sheet(isPresented: $showSettings) { SettingsSheet() }
    }

    private func menuRow(_ title: String, icon: String,
                         action: @escaping () -> Void) -> some View {
        Button {
            open = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: action)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundStyle(.primary)
                    .frame(width: 24)
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
    /// Tall cards (search) rise nearly to the top of the safe area.
    var tall = false
    /// Native drag indicator (search sheet spec).
    var showsGrabber = false
    var onOverDrag: (Bool) -> Void = { _ in }
    @ViewBuilder let content: Content

    private typealias Detent = PaneDetent
    @State private var drag: CGFloat = 0
    @State private var overDragging = false

    var body: some View {
        GeometryReader { geo in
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
                        }
                )
                .animation(.spring(response: 0.42, dampingFraction: 0.86), value: detent)
                .animation(.spring(response: 0.42, dampingFraction: 0.86), value: tall)
                .animation(.interactiveSpring(response: 0.15, dampingFraction: 0.9), value: drag)
        }
        .ignoresSafeArea(edges: .bottom)
    }
}

// MARK: - Dashboard (Explore pane content)

struct DashboardContent: View {
    let profile: Profile?
    let hits: [MyHit]
    let requests: [MyRequest]
    let connections: [Connection]
    let listings: [MapListing]
    let onOpenMyHits: () -> Void
    let onOpenConnections: () -> Void
    let onSelectListing: (MapListing) -> Void

    @Environment(\.panelExpanded) private var panelExpanded

    private var othersListings: [MapListing] {
        listings.filter { $0.ownerId != profile?.id }
    }

    private var firstName: String {
        (profile?.displayName ?? "there").split(separator: " ").first.map(String.init) ?? "there"
    }
    private var scheduledToday: Int {
        hits.filter { $0.status == .confirmed && Calendar.current.isDateInToday($0.startAt) }.count
    }
    private var hitsThisMonth: Int {
        hits.filter {
            $0.status == .completed
            && Calendar.current.isDate($0.startAt, equalTo: .now, toGranularity: .month)
        }.count
    }
    private var earnedThisMonthCents: Int {
        hits.filter {
            $0.status == .completed
            && $0.myRole == "owner"
            && Calendar.current.isDate($0.startAt, equalTo: .now, toGranularity: .month)
        }.compactMap(\.priceCents).reduce(0, +)
    }
    private var upNext: MyHit? {
        hits.filter { $0.status == .confirmed && $0.startAt > .now }
            .min { $0.startAt < $1.startAt }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center) {
                        Text("Welcome, \(firstName)")
                            .font(.system(size: 27, weight: .bold))
                        Spacer()
                        ProfileAvatarMenu()
                    }
                    Text(Date.now, format: .dateTime.weekday(.wide).month(.wide).day())
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                }

                HStack(spacing: 10) {
                    StatTile(value: "\(scheduledToday)", label: "Today", icon: "calendar")
                    StatTile(value: "\(hitsThisMonth)", label: "Hits this month", icon: "tennisball.fill")
                    if earnedThisMonthCents > 0 || profile?.offersPaidHits == true || profile?.offersLessons == true {
                        StatTile(value: earnedThisMonthCents.asPrice, label: "Earned this month", icon: "banknote")
                    } else {
                        StatTile(value: "\(requests.count)", label: "Pending requests", icon: "envelope")
                    }
                }

                if !requests.isEmpty {
                    Button(action: onOpenMyHits) {
                        HStack {
                            Image(systemName: "envelope.badge.fill")
                                .foregroundStyle(Theme.accent)
                            Text("\(requests.count) request\(requests.count == 1 ? "" : "s") waiting")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .background(Theme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                    }
                }

                if let next = upNext {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Up next").font(.headline)
                        Button(action: onOpenMyHits) {
                            HStack(spacing: 12) {
                                TypeBadge(type: next.type)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(next.otherName)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("\(next.startAt, format: .dateTime.weekday().hour().minute()) · \(next.courtName)")
                                        .font(.caption)
                                        .foregroundStyle(Color(.secondaryLabel))
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(14)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }

                if !connections.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Connections").font(.headline)
                            Spacer()
                            Button("See all", action: onOpenConnections)
                                .font(.subheadline)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(connections) { c in
                                    VStack(spacing: 4) {
                                        Circle()
                                            .fill(Theme.accent.opacity(0.15))
                                            .frame(width: 52, height: 52)
                                            .overlay(
                                                Text(String(c.displayName.prefix(1)))
                                                    .font(.headline)
                                                    .foregroundStyle(Theme.accent)
                                            )
                                        Text(c.displayName.split(separator: " ").first.map(String.init) ?? "")
                                            .font(.caption2)
                                            .foregroundStyle(Color(.secondaryLabel))
                                    }
                                    .onTapGesture(perform: onOpenConnections)
                                }
                            }
                        }
                    }
                }

                if !othersListings.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Available nearby").font(.headline)
                        ForEach(othersListings) { l in
                            Button { onSelectListing(l) } label: {
                                HStack(spacing: 12) {
                                    TypeBadge(type: l.type)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(l.ownerName)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text("\(l.windowStart, format: .dateTime.weekday().hour().minute()) · \(l.courtName ?? "Flexible area")")
                                            .font(.caption)
                                            .foregroundStyle(Color(.secondaryLabel))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if let p = l.priceCents {
                                        Text(p.asPrice)
                                            .font(.subheadline.bold())
                                            .monospacedDigit()
                                            .foregroundStyle(.primary)
                                    }
                                }
                                .padding(12)
                                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14))
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
        }
        .contentMargins(.bottom, 96, for: .scrollContent)
        .scrollIndicators(.hidden)
        .scrollDisabled(!panelExpanded)
    }
}

struct StatTile: View {
    let value: String
    let label: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(Theme.accent)
            Text(value)
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption2)
                .foregroundStyle(Color(.secondaryLabel))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14))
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
            price: l.priceCents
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
                        price: l.priceCents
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
                        price: l.priceCents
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
        parts.append(l.priceCents == nil ? "Free" : l.type.label)
        return parts.joined(separator: " · ")
    }

    private func resultRow(avatarInitial: String, title: String, meta1: String,
                           meta2: String?, price: Int?,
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
                    Text("Free")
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
