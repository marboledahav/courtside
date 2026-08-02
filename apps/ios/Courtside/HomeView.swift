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
    @State private var showProfile = false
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
        .sheet(isPresented: $showProfile) { ProfileView() }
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

            FloatingPane(detent: $paneDetent, onOverDrag: setBarHidden) {
                MyHitsContent(embedded: true)
            }
        }
        .tint(Theme.accent)
    }

    /// Search: a full-width card rising near the top; the map stays
    /// visible behind it. The system search field lives in the bar.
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

            FloatingPane(detent: $paneDetent, tall: true, onOverDrag: setBarHidden) {
                SearchCard(
                    courts: courts,
                    listings: listings,
                    onCourt: { tab = .explore; selectedCourt = $0 },
                    onListing: { tab = .explore; selectedListing = $0 }
                )
            }
        }
        .tint(Theme.accent)
    }

    private var topControls: some View {
        VStack {
            HStack {
                Button { showProfile = true } label: {
                    Text(String((app.profile?.displayName ?? "?").prefix(1)))
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44)
                        .glass(in: Circle())
                }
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
    var onOverDrag: (Bool) -> Void = { _ in }
    @ViewBuilder let content: Content

    private typealias Detent = PaneDetent
    @State private var drag: CGFloat = 0
    @State private var overDragging = false

    var body: some View {
        GeometryReader { geo in
            let heights: [Detent: CGFloat] = [
                .peek: 224,
                .mid: geo.size.height * 0.46,
                .full: geo.size.height - (tall ? 8 : 64),
            ]
            let peekH = heights[.peek] ?? 224
            let fullH = heights[.full] ?? 600
            let midH = heights[.mid] ?? 300
            let target = heights[detent] ?? 300
            let raw = target - drag
            // Rubber-band below the floor instead of shrinking further.
            let h = raw >= peekH
                ? min(raw, geo.size.height - 56)
                : peekH - (peekH - raw) * 0.35
            // Native-sheet side gaps at rest that dissolve to full width
            // as the card is pulled toward full height.
            let progress = fullH > midH ? max(0, min(1, (h - midH) / (fullH - midH))) : 1
            let sideInset = 9 * (1 - progress)

            // Grounded card: full width, extends under the floating system
            // bar to the screen bottom — the glass bar reads as part of the
            // card rather than a separate layer below it.
            content
                .environment(\.panelExpanded, detent == .full)
                .padding(.top, 14)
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
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome, \(firstName)")
                        .font(.title2.bold())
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

// MARK: - Search card (content of the native search-role tab)

struct SearchCard: View {
    let courts: [Court]
    let listings: [MapListing]
    let onCourt: (Court) -> Void
    let onListing: (MapListing) -> Void

    @State private var query = ""
    @FocusState private var focused: Bool

    private var matchedCourts: [Court] {
        query.isEmpty ? courts
            : courts.filter { $0.name.localizedCaseInsensitiveContains(query)
                || ($0.address ?? "").localizedCaseInsensitiveContains(query) }
    }
    private var matchedListings: [MapListing] {
        query.isEmpty ? listings
            : listings.filter { $0.ownerName.localizedCaseInsensitiveContains(query)
                || ($0.courtName ?? "").localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Search")
                .font(.title2.bold())
                .padding(.horizontal, 20)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color(.secondaryLabel))
                TextField("Location, player, or court", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focused)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color(.tertiaryLabel))
                    }
                }
            }
            .padding(11)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 20)

            List {
                if !matchedListings.isEmpty {
                    Section("Players available") {
                        ForEach(matchedListings) { l in
                            Button { onListing(l) } label: {
                                HStack {
                                    TypeBadge(type: l.type)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(l.ownerName)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Text("\(l.windowStart, format: .dateTime.weekday().hour().minute()) · \(l.courtName ?? "Flexible area")")
                                            .font(.caption)
                                            .foregroundStyle(Color(.secondaryLabel))
                                    }
                                    Spacer()
                                    if let p = l.priceCents {
                                        Text(p.asPrice).bold().monospacedDigit()
                                    }
                                }
                            }
                        }
                    }
                }
                if !matchedCourts.isEmpty {
                    Section("Courts") {
                        ForEach(matchedCourts) { c in
                            Button { onCourt(c) } label: {
                                HStack {
                                    Image(systemName: "sportscourt.fill")
                                        .foregroundStyle(Color(.systemIndigo))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(c.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                        if let a = c.address {
                                            Text(a)
                                                .font(.caption)
                                                .foregroundStyle(Color(.secondaryLabel))
                                        }
                                    }
                                    Spacer()
                                    if c.activeListingCount > 0 {
                                        Text("\(c.activeListingCount)")
                                            .font(.caption.bold())
                                            .foregroundStyle(.white)
                                            .frame(width: 22, height: 22)
                                            .background(Theme.accent, in: Circle())
                                    }
                                }
                            }
                        }
                    }
                }
                if matchedCourts.isEmpty && matchedListings.isEmpty {
                    ContentUnavailableView.search(text: query)
                        .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 4, for: .scrollContent)
            .contentMargins(.bottom, 90, for: .scrollContent)
        }
        .onAppear { focused = true }
    }
}
