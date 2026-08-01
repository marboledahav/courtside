import SwiftUI
import MapKit

// ============================================================
// Flighty-style shell: ONE persistent map. Everything else is a
// sheet or glass chrome floating over it.
//   * top-left: avatar -> Profile sheet
//   * top-right: courts/available toggle (single glass button)
//   * bottom: glass bar [Explore | + | My Hits] + detached search
//   * Explore tab -> dashboard bottom panel (welcome + stats)
//   * My Hits tab -> schedule bottom panel
// ============================================================

enum PanelTab { case explore, myHits }

struct HomeView: View {
    @Environment(AppState.self) private var app

    @State private var tab: PanelTab = {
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

    @State private var selectedCourt: Court?
    @State private var selectedListing: MapListing?
    @State private var pendingCourt: Court?
    @State private var pendingListing: MapListing?
    @State private var showCreate = false
    @State private var showSearch = false
    @State private var showProfile = false
    @State private var showConnections = false
    @State private var createPrefillCourt: Court?
    @State private var error: String?

    var body: some View {
        ZStack {
            ExploreMapLayer(
                mode: mode,
                courts: courts,
                listings: listings,
                mapCenter: $mapCenter,
                onSelectCourt: { selectedCourt = $0 },
                onSelectListing: { selectedListing = $0 }
            )
            .ignoresSafeArea()

            topControls

            BottomPanel {
                switch tab {
                case .explore:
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
                case .myHits:
                    MyHitsContent(embedded: true)
                }
            }

            bottomBar
        }
        .task { await load() }
        .onChange(of: app.refreshTick) { Task { await load() } }
        .sheet(item: $selectedCourt) { court in
            CourtDetailSheet(court: court, allListings: listings) {
                selectedCourt = nil
                createPrefillCourt = court
                showCreate = true
            }
            .presentationDetents([.height(340), .large])
            .presentationBackgroundInteraction(.enabled)
        }
        .sheet(item: $selectedListing) { listing in
            ListingDetailSheet(listing: listing, courts: courts)
                .presentationDetents([.height(440), .large])
        }
        .sheet(isPresented: $showCreate) {
            CreateListingView(
                courts: courts,
                prefillCourt: createPrefillCourt,
                areaCenter: mapCenter
            )
            .onDisappear { createPrefillCourt = nil }
        }
        .sheet(isPresented: $showSearch, onDismiss: {
            if let c = pendingCourt { selectedCourt = c; pendingCourt = nil }
            if let l = pendingListing { selectedListing = l; pendingListing = nil }
        }) {
            SearchSheet(
                courts: courts,
                listings: listings,
                onCourt: { pendingCourt = $0; showSearch = false },
                onListing: { pendingListing = $0; showSearch = false }
            )
        }
        .sheet(isPresented: $showProfile) { ProfileView() }
        .sheet(isPresented: $showConnections) { ConnectionsView() }
        .alert("Something went wrong", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    // MARK: chrome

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

    private var bottomBar: some View {
        VStack {
            Spacer()
            HStack(spacing: 12) {
                HStack(spacing: 2) {
                    barItem(.explore, icon: "map.fill", label: "Explore")
                    Button { showCreate = true } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(Theme.accent, in: Circle())
                    }
                    .padding(.horizontal, 6)
                    barItem(.myHits, icon: "calendar", label: "My Hits")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .glass(in: Capsule())

                Button { showSearch = true } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 54, height: 54)
                        .glass(in: Circle())
                }
                .accessibilityLabel("Search")
            }
            .padding(.bottom, 6)
        }
    }

    private func barItem(_ t: PanelTab, icon: String, label: String) -> some View {
        Button {
            withAnimation(.snappy) { tab = t }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                Text(label).font(.caption2.weight(.semibold))
            }
            .foregroundStyle(tab == t ? Theme.accent : .secondary)
            .frame(width: 72, height: 46)
            .background(
                tab == t ? AnyShapeStyle(Theme.accent.opacity(0.12)) : AnyShapeStyle(.clear),
                in: Capsule()
            )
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

// MARK: - Draggable bottom panel (peek / mid / full)

/// True only when the panel is at full height — content scroll views
/// should disable scrolling otherwise so drags resize the panel.
private struct PanelExpandedKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var panelExpanded: Bool {
        get { self[PanelExpandedKey.self] }
        set { self[PanelExpandedKey.self] = newValue }
    }
}

struct BottomPanel<Content: View>: View {
    @ViewBuilder let content: Content

    private enum Detent: CaseIterable { case peek, mid, full }
    @State private var detent: Detent = .mid
    @GestureState private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let heights: [Detent: CGFloat] = [
                .peek: 200,
                .mid: geo.size.height * 0.47,
                .full: geo.size.height - 66,
            ]
            let target = heights[detent] ?? 300
            let h = min(max(140, target - drag), geo.size.height - 60)

            VStack(spacing: 0) {
                Capsule()
                    .fill(.tertiary)
                    .frame(width: 36, height: 5)
                    .padding(.top, 9)
                    .padding(.bottom, 5)
                content
                    .environment(\.panelExpanded, detent == .full)
            }
            .frame(maxWidth: .infinity)
            .frame(height: h, alignment: .top)
            .background(
                .regularMaterial,
                in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28)
            )
            .shadow(color: .black.opacity(0.14), radius: 14, y: -3)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .gesture(
                DragGesture(minimumDistance: 8)
                    .updating($drag) { value, state, _ in
                        state = value.translation.height
                    }
                    .onEnded { value in
                        let projected = target - value.translation.height
                            - value.predictedEndTranslation.height * 0.25
                        detent = Detent.allCases.min {
                            abs((heights[$0] ?? 0) - projected) < abs((heights[$1] ?? 0) - projected)
                        } ?? .mid
                    }
            )
            .animation(.spring(response: 0.42, dampingFraction: 0.86), value: detent)
            .ignoresSafeArea(edges: .bottom)
        }
    }
}

// MARK: - Dashboard (Explore tab panel)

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
        .contentMargins(.bottom, 120, for: .scrollContent)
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

// MARK: - Search sheet

struct SearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    let courts: [Court]
    let listings: [MapListing]
    let onCourt: (Court) -> Void
    let onListing: (MapListing) -> Void

    @State private var query = ""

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
        NavigationStack {
            List {
                if !matchedListings.isEmpty {
                    Section("Available now") {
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
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if let p = l.priceCents { Text(p.asPrice).bold() }
                                }
                            }
                        }
                    }
                }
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
                                        Text(a).font(.caption).foregroundStyle(.secondary)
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
            .searchable(text: $query, prompt: "Courts, players…")
            .navigationTitle("Search")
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
