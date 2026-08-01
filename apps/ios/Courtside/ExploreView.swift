import SwiftUI
import MapKit

enum ExploreMode: String, CaseIterable {
    case available = "Available"
    case courts = "Courts"
}

struct ExploreView: View {
    @Environment(AppState.self) private var app

    @State private var mode: ExploreMode = .available
    @State private var camera: MapCameraPosition = .region(
        // Santa Monica dev region; will follow user location later
        MKCoordinateRegion(
            center: .init(latitude: 34.012, longitude: -118.472),
            span: .init(latitudeDelta: 0.09, longitudeDelta: 0.09)
        )
    )
    @State private var mapCenter = CLLocationCoordinate2D(latitude: 34.012, longitude: -118.472)

    @State private var courts: [Court] = []
    @State private var listings: [MapListing] = []
    @State private var selectedCourt: Court?
    @State private var selectedListing: MapListing?
    @State private var showCreate = false
    @State private var createPrefillCourt: Court?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Map(position: $camera) {
                    if mode == .courts {
                        ForEach(courts) { court in
                            Annotation(court.name, coordinate: court.coordinate) {
                                CourtMarker(court: court)
                                    .onTapGesture { selectedCourt = court }
                            }
                        }
                    } else {
                        ForEach(listings.filter { $0.coordinate != nil }) { listing in
                            Annotation(listing.ownerName, coordinate: listing.coordinate!) {
                                ListingMarker(listing: listing)
                                    .onTapGesture { selectedListing = listing }
                            }
                        }
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .onMapCameraChange(frequency: .onEnd) { ctx in
                    mapCenter = ctx.camera.centerCoordinate
                }

                controls
            }
            .navigationTitle("Explore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await load() } } label: {
                        Image(systemName: "arrow.clockwise")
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
                showCreate = true
            }
            .presentationDetents([.height(320), .large])
            .presentationBackgroundInteraction(.enabled)
        }
        .sheet(item: $selectedListing) { listing in
            ListingDetailSheet(listing: listing, courts: courts)
                .presentationDetents([.height(420), .large])
        }
        .sheet(isPresented: $showCreate) {
            CreateListingView(
                courts: courts,
                prefillCourt: createPrefillCourt,
                areaCenter: mapCenter
            )
            .onDisappear { createPrefillCourt = nil }
        }
        .alert("Couldn't load", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            HStack {
                Spacer()
                Button { showCreate = true } label: {
                    Image(systemName: "plus")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(Theme.accent, in: Circle())
                        .shadow(radius: 4, y: 2)
                }
                .padding(.trailing, 16)
            }

            HStack(spacing: 0) {
                ForEach(ExploreMode.allCases, id: \.self) { m in
                    Button {
                        withAnimation(.snappy) { mode = m }
                    } label: {
                        Text(m == .available ? "Available (\(listings.count))" : "Courts (\(courts.count))")
                            .font(.subheadline.weight(.semibold))
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity)
                            .background(mode == m ? Theme.accent : .clear, in: Capsule())
                            .foregroundStyle(mode == m ? .white : .primary)
                    }
                }
            }
            .padding(4)
            .background(.regularMaterial, in: Capsule())
            .padding(.horizontal, 40)
            .padding(.bottom, 8)
        }
    }

    private func load() async {
        do {
            async let c = Api.courts()
            async let l = Api.mapListings()
            courts = try await c
            listings = try await l
        } catch {
            self.error = friendlyError(error)
        }
    }
}

// MARK: - Markers

struct CourtMarker: View {
    let court: Court
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: "figure.tennis")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Color(.systemIndigo), in: RoundedRectangle(cornerRadius: 10))
                .shadow(radius: 2, y: 1)
            if court.activeListingCount > 0 {
                Text("\(court.activeListingCount)")
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(Theme.accent, in: Circle())
                    .offset(x: 7, y: -7)
            }
        }
    }
}

struct ListingMarker: View {
    let listing: MapListing
    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: listing.type.icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Theme.tint(for: listing.type), in: Circle())
                .shadow(radius: 2, y: 1)
            if let price = listing.priceCents {
                Text(price.asPrice)
                    .font(.caption2.bold())
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(.regularMaterial, in: Capsule())
            }
        }
    }
}

// MARK: - Satellite thumbnail (court "photo" until real photos exist)

struct SatelliteThumb: View {
    let coordinate: CLLocationCoordinate2D
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
                    .overlay(ProgressView())
            }
        }
        .frame(height: 140)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .task(id: "\(coordinate.latitude),\(coordinate.longitude)") {
            let options = MKMapSnapshotter.Options()
            options.region = MKCoordinateRegion(
                center: coordinate,
                latitudinalMeters: 220, longitudinalMeters: 220)
            options.size = CGSize(width: 600, height: 280)
            options.mapType = .satellite
            let snap = try? await MKMapSnapshotter(options: options).start()
            image = snap?.image
        }
    }
}

// MARK: - Court detail sheet

struct CourtDetailSheet: View {
    let court: Court
    let allListings: [MapListing]
    let onPostHere: () -> Void

    private var listingsHere: [MapListing] {
        allListings.filter { $0.courtId == court.id }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    SatelliteThumb(coordinate: court.coordinate)
                        .listRowInsets(EdgeInsets())
                    VStack(alignment: .leading, spacing: 4) {
                        if let address = court.address {
                            Text(address).font(.subheadline).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 10) {
                            if let n = court.courtCount { detail("\(n) courts") }
                            if let s = court.surface { detail(s.capitalized) }
                            if let lights = court.lights, lights { detail("Lights") }
                            if let a = court.access { detail(a.capitalized) }
                        }
                    }
                }

                if !listingsHere.isEmpty {
                    Section("Available here") {
                        ForEach(listingsHere) { l in
                            HStack {
                                TypeBadge(type: l.type)
                                VStack(alignment: .leading) {
                                    Text(l.ownerName).font(.subheadline.weight(.medium))
                                    Text(l.windowStart, format: .dateTime.weekday().hour().minute())
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let p = l.priceCents { Text(p.asPrice).bold() }
                            }
                        }
                    }
                }

                Section {
                    Button { onPostHere() } label: {
                        Label("Post availability here", systemImage: "plus.circle.fill")
                    }
                    Link(destination: URL(string:
                        "https://maps.apple.com/?daddr=\(court.lat),\(court.lng)")!) {
                        Label("Directions", systemImage: "arrow.triangle.turn.up.right.circle")
                    }
                }
            }
            .navigationTitle(court.name)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(.quaternary, in: Capsule())
    }
}

// MARK: - Listing detail sheet (+ request composer)

struct ListingDetailSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    let listing: MapListing
    let courts: [Court]

    @State private var proposedStart: Date
    @State private var chosenCourtId: UUID?
    @State private var optionCourtIds: [UUID] = []
    @State private var message = ""
    @State private var busy = false
    @State private var error: String?
    @State private var sent = false

    init(listing: MapListing, courts: [Court]) {
        self.listing = listing
        self.courts = courts
        _proposedStart = State(initialValue: listing.windowStart)
        _chosenCourtId = State(initialValue: listing.courtId)
    }

    private var isMine: Bool { listing.ownerId == app.profile?.id }

    /// Courts the requester may propose, per location mode.
    private var eligibleCourts: [Court] {
        switch listing.locationMode {
        case .fixedCourt: return courts.filter { $0.id == listing.courtId }
        case .courtOptions: return courts.filter { optionCourtIds.contains($0.id) }
        case .flexibleArea:
            guard let center = listing.coordinate, let radius = listing.areaRadiusM
            else { return courts }
            let area = CLLocation(latitude: center.latitude, longitude: center.longitude)
            return courts.filter {
                CLLocation(latitude: $0.lat, longitude: $0.lng)
                    .distance(from: area) <= Double(radius) + 1000
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(listing.ownerName).font(.title3.bold())
                            HStack(spacing: 8) {
                                TypeBadge(type: listing.type)
                                if let ntrp = listing.ownerNtrp {
                                    Text("NTRP \(ntrp.asNtrp)")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        Spacer()
                        if let p = listing.priceCents {
                            Text(p.asPrice).font(.title2.bold())
                        }
                    }
                    if let d = listing.description {
                        Text(d).font(.subheadline)
                    }
                    LabeledContent("Available") {
                        Text("\(listing.windowStart, format: .dateTime.weekday(.wide).hour().minute()) – \(listing.windowEnd, format: .dateTime.hour().minute())")
                    }
                    LabeledContent("Session") { Text("\(listing.durationMin) min") }
                    if let lo = listing.levelMin, let hi = listing.levelMax {
                        LabeledContent("Level") { Text("\(lo.asNtrp)–\(hi.asNtrp)") }
                    }
                    if listing.locationMode == .flexibleArea, let r = listing.areaRadiusM {
                        LabeledContent("Area") {
                            Text("~\(String(format: "%.1f", Double(r) / 1000)) km around shown point")
                        }
                    }
                }

                if !isMine && !sent {
                    Section("Propose a session") {
                        DatePicker("Start", selection: $proposedStart,
                                   in: listing.windowStart...listing.windowEnd,
                                   displayedComponents: [.date, .hourAndMinute])
                        if listing.locationMode != .fixedCourt {
                            Picker("Court", selection: $chosenCourtId) {
                                Text("Choose…").tag(UUID?.none)
                                ForEach(eligibleCourts) { c in
                                    Text(c.name).tag(UUID?.some(c.id))
                                }
                            }
                        } else if let name = listing.courtName {
                            LabeledContent("Court") { Text(name) }
                        }
                        TextField("Message (optional)", text: $message, axis: .vertical)
                            .lineLimit(2...4)
                    }

                    if let error {
                        Section { Text(error).foregroundStyle(.red).font(.footnote) }
                    }

                    Section {
                        Button(action: send) {
                            HStack {
                                Spacer()
                                if busy { ProgressView() } else { Text("Send request").bold() }
                                Spacer()
                            }
                        }
                        .disabled(busy)
                    }
                } else if sent {
                    Section {
                        Label("Request sent — you'll see it in My Hits.",
                              systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
            .navigationTitle(listing.type.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task {
            if listing.locationMode == .courtOptions {
                optionCourtIds = (try? await Api.courtOptions(listingId: listing.id)) ?? []
            }
        }
    }

    private func send() {
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await Api.createRequest(.init(
                    p_listing_id: listing.id,
                    p_proposed_start: proposedStart.pgString,
                    p_court_id: listing.locationMode == .fixedCourt ? nil : chosenCourtId,
                    p_message: message.isEmpty ? nil : message
                ))
                sent = true
                app.didWrite()
            } catch {
                self.error = friendlyError(error)
            }
        }
    }
}
