import SwiftUI
import MapKit

enum ExploreMode: String, CaseIterable {
    case available = "Available"
    case courts = "Courts"
}

/// The persistent map underneath the whole app. Selection and data
/// are owned by HomeView; this layer only renders and reports.
struct ExploreMapLayer: View {
    let mode: ExploreMode
    let courts: [Court]
    let listings: [MapListing]
    /// Shared source of truth for the visible region, as CONCRETE values.
    /// (A shared MapCameraPosition binding cannot sync user pans — after
    /// user interaction it becomes an opaque user-positioned state, which
    /// is why sibling maps drifted apart.) Each map writes its region here
    /// and re-seeds its own camera from it whenever its tab appears.
    @Binding var region: MKCoordinateRegion
    @Binding var mapCenter: CLLocationCoordinate2D
    /// Bump to programmatically re-seed the camera from `region`
    /// (e.g. centering a marker from the dashboard) — onAppear alone
    /// only covers tab switches.
    var seedTick = 0
    let onSelectCourt: (Court) -> Void
    let onSelectListing: (MapListing) -> Void

    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $camera) {
            if mode == .courts {
                ForEach(courts) { court in
                    Annotation(court.name, coordinate: court.coordinate) {
                        CourtMarker(court: court)
                            .onTapGesture { onSelectCourt(court) }
                    }
                }
            } else {
                ForEach(listings.filter { $0.coordinate != nil }) { listing in
                    Annotation(listing.ownerName, coordinate: listing.coordinate!) {
                        ListingMarker(listing: listing)
                            .onTapGesture { onSelectListing(listing) }
                    }
                }
            }
        }
        .mapStyle(.standard(
            elevation: .realistic,
            pointsOfInterest: .including([.park, .beach, .marina, .stadium]),
            showsTraffic: false
        ))
        .onMapCameraChange(frequency: .onEnd) { ctx in
            mapCenter = ctx.camera.centerCoordinate
            region = ctx.region
        }
        .onAppear {
            camera = .region(region)
        }
        .onChange(of: seedTick) {
            withAnimation(.easeInOut(duration: 0.5)) {
                camera = .region(region)
            }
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
                .background(Theme.forest, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(.white.opacity(0.25), lineWidth: 1)
                )
                .shadow(color: Theme.forestDeep.opacity(0.35), radius: 3, y: 1)
            // Live activity here reads in signal green.
            if court.activeListingCount > 0 {
                Text("\(court.activeListingCount)")
                    .font(.caption2.bold())
                    .foregroundStyle(Theme.forestDeep)
                    .frame(width: 18, height: 18)
                    .background(Theme.signal, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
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
                .foregroundStyle(listing.type == .freeHit ? Theme.forestDeep : .white)
                .frame(width: 34, height: 34)
                .background(Theme.tint(for: listing.type), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
                .shadow(color: Theme.forestDeep.opacity(0.3), radius: 3, y: 1)
            // Paid types without a price are quote-mode, never free.
            if listing.priceCents != nil || listing.type != .freeHit {
                Text(priceLabel(type: listing.type, priceCents: listing.priceCents))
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
                        } else if listing.type != .freeHit {
                            Text("Quote")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.secondary)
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
                        Label("Request sent — you'll see it in your Schedule.",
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
