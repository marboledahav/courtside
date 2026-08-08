import SwiftUI
import MapKit

// ============================================================
// The Passport: the user's all-time record as a collectible,
// premium module — the ONE rich visual on the white dashboard.
// Compact dark card under the Explore header that zooms into a
// full-screen record page with a shareable rendered image.
// "Playzen" is the working product name — one constant, so the
// rename before TestFlight is a one-line change.
// ============================================================

private let passportBrand = "Playzen"

// MARK: - Stats

enum StatPeriod: String, CaseIterable, Identifiable {
    case allTime = "All-Time"
    case thisYear = "This Year"
    case thisMonth = "This Month"

    var id: String { rawValue }

    /// nil = no lower bound.
    var start: Date? {
        let cal = Calendar.current
        switch self {
        case .allTime: return nil
        case .thisYear: return cal.date(from: cal.dateComponents([.year], from: .now))
        case .thisMonth: return cal.date(from: cal.dateComponents([.year, .month], from: .now))
        }
    }
}

/// Everything on the passport derives from completed sessions —
/// the record is built, never self-reported.
struct PassportStats {
    let sessions: Int
    let activeMinutes: Int
    let people: Int
    let favoriteVenue: (name: String, count: Int)?
    let mostPlayedWith: (name: String, count: Int)?
    let lastSession: Date?
    /// Venue ids ordered most-visited first — seeds the map motifs
    /// so the same record always draws the same constellation.
    let venueIds: [UUID]

    var places: Int { venueIds.count }

    init(hits: [MyHit], period: StatPeriod = .allTime) {
        let completed = hits.filter { hit in
            hit.status == .completed && (period.start.map { hit.startAt >= $0 } ?? true)
        }
        sessions = completed.count
        activeMinutes = completed.reduce(0) { $0 + $1.durationMin }
        people = Set(completed.map(\.otherId)).count
        lastSession = completed.map(\.startAt).max()

        let byVenue = Dictionary(grouping: completed, by: \.courtId)
        venueIds = byVenue.sorted { $0.value.count > $1.value.count }.map(\.key)
        favoriteVenue = byVenue
            .max { $0.value.count < $1.value.count }
            .flatMap { entry in entry.value.first.map { ($0.courtName, entry.value.count) } }

        let byPerson = Dictionary(grouping: completed, by: \.otherId)
        mostPlayedWith = byPerson
            .max { $0.value.count < $1.value.count }
            .flatMap { entry in entry.value.first.map { ($0.otherName, entry.value.count) } }
    }

    /// 0 -> "0h", 45min -> "45m", 90min -> "1.5h", 32h -> "32h"
    var activeLabel: String {
        if activeMinutes == 0 { return "0h" }
        if activeMinutes < 60 { return "\(activeMinutes)m" }
        let hours = Double(activeMinutes) / 60
        if hours < 10 {
            let tenth = (hours * 10).rounded() / 10
            return tenth == tenth.rounded()
                ? "\(Int(tenth))h" : String(format: "%.1fh", tenth)
        }
        return "\(Int(hours.rounded()))h"
    }
}

// MARK: - Palette

/// Deep court green, near-black — deliberately outside the white
/// dashboard language so the card reads as a credential.
private enum Ink {
    static let top = Color(red: 0.058, green: 0.140, blue: 0.104)
    static let bottom = Color(red: 0.014, green: 0.051, blue: 0.038)
    static let glow = Color(red: 0.31, green: 0.80, blue: 0.51)

    static var gradient: LinearGradient {
        LinearGradient(colors: [top, bottom],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Dashboard section (card + full-page presentation)

struct PassportSection: View {
    let profile: Profile?
    let hits: [MyHit]
    let courts: [Court]
    let memberSince: Date?
    /// Zero-state CTA — routes into the play composer.
    let onFindSomeone: () -> Void

    @State private var showPage = false
    @Namespace private var zoom

    var body: some View {
        Button {
            showPage = true
        } label: {
            PassportCard(
                stats: PassportStats(hits: hits),
                memberSince: memberSince,
                onFindSomeone: onFindSomeone
            )
        }
        .buttonStyle(PassportPressStyle())
        .matchedTransitionSource(id: "passport-card", in: zoom)
        .sensoryFeedback(.impact(weight: .light), trigger: showPage) { _, opened in opened }
        .fullScreenCover(isPresented: $showPage) {
            PassportPage(
                displayName: profile?.displayName ?? "Player",
                hits: hits,
                courts: courts,
                memberSince: memberSince
            )
            .navigationTransition(.zoom(sourceID: "passport-card", in: zoom))
        }
    }
}

private struct PassportPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.8),
                       value: configuration.isPressed)
    }
}

// MARK: - Compact card

struct PassportCard: View {
    let stats: PassportStats
    let memberSince: Date?
    let onFindSomeone: () -> Void

    private var started: Bool { stats.sessions > 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("ALL-TIME \(passportBrand.uppercased()) PASSPORT")
                        .font(.caption2.weight(.semibold))
                        .kerning(1.4)
                        .foregroundStyle(.white.opacity(0.62))
                    if let memberSince {
                        Text("Member since \(memberSince.formatted(.dateTime.month(.abbreviated).year()))")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.38))
                    }
                }
                Spacer()
                seal
            }

            if started {
                Spacer(minLength: 24)
                statGrid
            } else {
                Spacer(minLength: 26)
                Text("Your \(passportBrand) Passport starts here")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Text("Complete your first session to begin building your record.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.top, 5)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 18)
                Button(action: onFindSomeone) {
                    Text("Find someone to play")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Ink.bottom)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: started ? 178 : 196)
        .background {
            ZStack {
                Ink.gradient
                RadialGradient(colors: [Ink.glow.opacity(0.16), .clear],
                               center: .init(x: 0.85, y: 0.1),
                               startRadius: 0, endRadius: 260)
                RouteMotif(venueIds: stats.venueIds, dim: !started)
                    .padding(.horizontal, 6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.white.opacity(0.09), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var statGrid: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 12) {
                stat("\(stats.sessions)", "Sessions")
                stat(stats.activeLabel, "Active time")
            }
            HStack(spacing: 12) {
                stat("\(stats.places)", "Places played")
                stat("\(stats.people)", "People connected")
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
            Text(label.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .kerning(0.8)
                .foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Wordless passport-seal detail: concentric rings and a dot.
    private var seal: some View {
        ZStack {
            Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1)
                .frame(width: 20, height: 20)
            Circle().strokeBorder(.white.opacity(0.2), lineWidth: 1)
                .frame(width: 13, height: 13)
            Circle().fill(Ink.glow.opacity(0.9))
                .frame(width: 4, height: 4)
        }
    }
}

// MARK: - Full page

struct PassportPage: View {
    @Environment(\.dismiss) private var dismiss

    let displayName: String
    let hits: [MyHit]
    let courts: [Court]
    let memberSince: Date?

    @State private var period: StatPeriod = .allTime
    @State private var shareImage: UIImage?
    /// Retained while the activity sheet is up — see presentShareSheet.
    @State private var shareWindow: UIWindow?

    private var stats: PassportStats { PassportStats(hits: hits, period: period) }
    private var allTime: PassportStats { PassportStats(hits: hits) }

    var body: some View {
        ZStack(alignment: .top) {
            Ink.gradient.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if allTime.venueIds.isEmpty {
                        WaitingField()
                            .frame(height: 230)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 30)
                    } else {
                        PassportHeroMap(hits: hits, courts: courts)
                            .frame(height: 320)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 14)
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(passportBrand) Passport")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(.white)
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.55))
                            .padding(.top, 3)

                        periodChips
                            .padding(.top, 18)

                        statGrid
                            .padding(.top, 26)

                        if allTime.sessions == 0 {
                            emptyBlock
                                .padding(.top, 30)
                        } else {
                            detailRows
                                .padding(.top, 30)
                        }

                        footer
                            .padding(.top, 36)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.bottom, 40, for: .scrollContent)

            topBar
        }
        .preferredColorScheme(.dark)
        .task(id: period) { renderShareCard() }
    }

    private var subtitle: String {
        var parts = [displayName]
        if let memberSince {
            parts.append("Member since \(memberSince.formatted(.dateTime.month(.abbreviated).year()))")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: chrome

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .accessibilityLabel("Close passport")
            Spacer()
            Button {
                presentShareSheet()
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .disabled(shareImage == nil)
            .accessibilityLabel("Share passport")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var periodChips: some View {
        HStack(spacing: 8) {
            ForEach(StatPeriod.allCases) { p in
                Button {
                    withAnimation(.snappy(duration: 0.22)) { period = p }
                } label: {
                    Text(p.rawValue)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(period == p ? Ink.bottom : .white.opacity(0.7))
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(
                            period == p ? .white : .white.opacity(0.1),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: stats

    private var statGrid: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 12) {
                bigStat("\(stats.sessions)", "Sessions")
                bigStat(stats.activeLabel, "Active time")
            }
            HStack(spacing: 12) {
                bigStat("\(stats.places)", "Places played")
                bigStat("\(stats.people)", "People connected")
            }
        }
    }

    private func bigStat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText())
            Text(label.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .kerning(1)
                .foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: secondary details

    @ViewBuilder
    private var detailRows: some View {
        VStack(spacing: 0) {
            if let venue = stats.favoriteVenue {
                detailRow("Favorite venue", venue.name,
                          note: "\(venue.count)× played")
            }
            if let person = stats.mostPlayedWith {
                detailRow("Most played with", person.name,
                          note: "\(person.count) session\(person.count == 1 ? "" : "s")")
            }
            if let last = stats.lastSession {
                detailRow("Last on court",
                          last.formatted(.dateTime.month(.abbreviated).day()),
                          note: last.formatted(.relative(presentation: .named)),
                          divider: false)
            }
            if stats.sessions == 0 {
                Text("No sessions in this period yet.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func detailRow(_ label: String, _ value: String,
                           note: String? = nil, divider: Bool = true) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.55))
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(value)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let note {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.4))
                    }
                }
            }
            .padding(.vertical, 11)
            if divider {
                Divider().overlay(.white.opacity(0.08))
            }
        }
    }

    private var emptyBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Your \(passportBrand) Passport starts here")
                .font(.headline)
                .foregroundStyle(.white)
            Text("Complete your first session to begin building your record.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Built through completed sessions")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.35))
            MRZStrip(name: displayName, stats: stats, memberSince: memberSince)
        }
    }

    // MARK: share

    @MainActor
    private func renderShareCard() {
        let renderer = ImageRenderer(content: PassportShareCard(
            displayName: displayName,
            stats: stats,
            periodLabel: period.rawValue,
            memberSince: memberSince
        ))
        renderer.scale = 3
        renderer.proposedSize = .init(width: 360, height: 480)
        shareImage = renderer.uiImage
    }

    /// Present the activity sheet from a fresh overlay window. Any
    /// presentation routed through the zoom-transitioned cover's own
    /// controller chain gets swallowed (ShareLink even dismissed the
    /// cover), so the sheet gets a window of its own above everything.
    @MainActor
    private func presentShareSheet() {
        if shareImage == nil { renderShareCard() }
        guard let shareImage,
              let scene = UIApplication.shared.connectedScenes
                  .compactMap({ $0 as? UIWindowScene })
                  .first(where: { $0.activationState == .foregroundActive })
        else { return }

        let host = UIViewController()
        host.view.backgroundColor = .clear
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.windowLevel = .alert + 1
        window.backgroundColor = .clear
        window.makeKeyAndVisible()
        shareWindow = window

        let activity = UIActivityViewController(
            activityItems: [shareImage], applicationActivities: nil)
        activity.completionWithItemsHandler = { _, _, _, _ in
            shareWindow?.isHidden = true
            shareWindow = nil
        }
        host.present(activity, animated: true)
    }
}

// MARK: - MRZ strip (passport machine-readable-zone flair)

private struct MRZStrip: View {
    let name: String
    let stats: PassportStats
    let memberSince: Date?

    private static let width = 40

    private func pad(_ s: String) -> String {
        String(s.padding(toLength: Self.width, withPad: "<", startingAt: 0))
    }

    private var lines: (String, String) {
        let clean = name.uppercased().filter(\.isLetter)
        let surname = clean.isEmpty ? "PLAYER" : clean
        let since = memberSince.map { $0.formatted(.dateTime.year()) } ?? "2026"
        return (
            pad("PZN<\(surname)<<\(passportBrand.uppercased())<PASSPORT"),
            pad("S\(stats.sessions)<T\(stats.activeLabel.uppercased())<P\(stats.places)<C\(stats.people)<<EST\(since)")
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(lines.0)
            Text(lines.1)
        }
        .font(.system(size: 11, design: .monospaced))
        .kerning(1)
        .lineLimit(1)
        .foregroundStyle(.white.opacity(0.26))
        .accessibilityHidden(true)
    }
}

// MARK: - Motifs

/// Deterministic unit-square point from a UUID — venue dots must not
/// jump between renders or launches (String.hashValue is seeded per
/// process, so hash the raw bytes instead).
private func unitPoint(for id: UUID, salt: UInt64 = 0) -> CGPoint {
    let b = id.uuid
    var h: UInt64 = 0x9E37_79B9_7F4A_7C15 &+ salt
    for byte in [b.0, b.1, b.2, b.3, b.4, b.5, b.6, b.7,
                 b.8, b.9, b.10, b.11, b.12, b.13, b.14, b.15] {
        h = (h ^ UInt64(byte)) &* 0x1000_0000_01B3
    }
    let x = Double((h >> 11) & 0x3FF) / 1023
    let y = Double((h >> 33) & 0x3FF) / 1023
    return CGPoint(x: x, y: y)
}

private func smoothPath(through points: [CGPoint]) -> Path {
    var path = Path()
    guard let first = points.first else { return path }
    path.move(to: first)
    guard points.count > 1 else { return path }
    for i in 1..<points.count {
        let previous = points[i - 1]
        let mid = CGPoint(x: (previous.x + points[i].x) / 2,
                          y: (previous.y + points[i].y) / 2)
        path.addQuadCurve(to: mid, control: previous)
    }
    path.addLine(to: points[points.count - 1])
    return path
}

/// Card background: faint court lines top-left, a route of venue
/// dots winding across the card. Abstract, never literal.
private struct RouteMotif: View {
    let venueIds: [UUID]
    var dim = false

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height

            // Court-line texture: two thin lines and a service-T corner.
            var court = Path()
            court.move(to: .init(x: 0, y: h * 0.30))
            court.addLine(to: .init(x: w * 0.58, y: h * 0.30))
            court.move(to: .init(x: w * 0.30, y: 0))
            court.addLine(to: .init(x: w * 0.30, y: h * 0.52))
            court.move(to: .init(x: 0, y: h * 0.52))
            court.addLine(to: .init(x: w * 0.58, y: h * 0.52))
            context.stroke(court, with: .color(.white.opacity(0.05)), lineWidth: 1)

            // Route: venues (or a generic path pre-first-session)
            // spread left-to-right with seeded vertical drift.
            let slots = max(venueIds.count, 5)
            let shown = min(slots, 7)
            let points: [CGPoint] = (0..<shown).map { i in
                let x = w * (0.06 + 0.88 * Double(i) / Double(max(shown - 1, 1)))
                let unit: CGPoint = i < venueIds.count
                    ? unitPoint(for: venueIds[i])
                    : CGPoint(x: 0.5, y: [0.3, 0.62, 0.42, 0.68, 0.35][i % 5])
                // Upper-middle band only — the glow dots must not sit
                // under the stat numerals or labels.
                let y = h * (0.14 + 0.34 * unit.y)
                return CGPoint(x: x, y: y)
            }

            context.stroke(
                smoothPath(through: points),
                with: .color(.white.opacity(dim ? 0.10 : 0.16)),
                style: .init(lineWidth: 1.3, lineCap: .round)
            )

            for (i, p) in points.enumerated() {
                let isVenue = i < venueIds.count && !dim
                if isVenue {
                    context.drawLayer { layer in
                        layer.addFilter(.blur(radius: 5))
                        layer.fill(
                            Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)),
                            with: .color(Ink.glow.opacity(0.5))
                        )
                    }
                    context.fill(
                        Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)),
                        with: .color(.white.opacity(0.95))
                    )
                } else {
                    context.fill(
                        Path(ellipseIn: CGRect(x: p.x - 1.8, y: p.y - 1.8, width: 3.6, height: 3.6)),
                        with: .color(.white.opacity(dim ? 0.22 : 0.3))
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Pre-first-session hero: a faint lattice and one waiting home
/// ring — the map earns its place once there's somewhere to map.
private struct WaitingField: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let spacing: CGFloat = 26
            var y: CGFloat = spacing / 2
            while y < h {
                var x: CGFloat = spacing / 2
                while x < w {
                    context.fill(
                        Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)),
                        with: .color(.white.opacity(0.05))
                    )
                    x += spacing
                }
                y += spacing
            }
            let c = CGPoint(x: w / 2, y: h / 2)
            context.stroke(
                Path(ellipseIn: CGRect(x: c.x - 26, y: c.y - 26, width: 52, height: 52)),
                with: .color(.white.opacity(0.14)), lineWidth: 1
            )
            context.stroke(
                Path(ellipseIn: CGRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18)),
                with: .color(Ink.glow.opacity(0.5)), lineWidth: 1.2
            )
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)),
                with: .color(.white.opacity(0.6))
            )
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Hero map (real geography, live record)

/// Your tennis life mapped out: a live dark map of the area you
/// actually play in — pan and zoom freely — each venue pulsing
/// under a thin ACTIVE etch. The camera opens framing everywhere
/// you've played; annotations stay glued to real geography.
private struct PassportHeroMap: View {
    let hits: [MyHit]
    let courts: [Court]

    /// Local camera only — never bind the shell's shared region into
    /// a second Map (see the map-sync gotcha in HomeView).
    @State private var camera: MapCameraPosition = .automatic
    @State private var pulsing = false

    /// Played venues, most-visited first (index 0 = home base).
    private var venues: [(id: UUID, coordinate: CLLocationCoordinate2D, visits: Int)] {
        Dictionary(grouping: hits.filter { $0.status == .completed }, by: \.courtId)
            .compactMap { id, sessions in
                courts.first { $0.id == id }.map { (id, $0.coordinate, sessions.count) }
            }
            .sorted { $0.visits > $1.visits }
    }

    /// Everywhere you've played, with breathing room.
    private var fitRegion: MKCoordinateRegion {
        let lats = venues.map(\.coordinate.latitude)
        let lngs = venues.map(\.coordinate.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLng = lngs.min(), let maxLng = lngs.max()
        else {
            return MKCoordinateRegion(
                center: .init(latitude: 34.012, longitude: -118.472),
                span: .init(latitudeDelta: 0.05, longitudeDelta: 0.05))
        }
        return MKCoordinateRegion(
            center: .init(latitude: (minLat + maxLat) / 2,
                          longitude: (minLng + maxLng) / 2),
            span: .init(latitudeDelta: max((maxLat - minLat) * 2.1, 0.022),
                        longitudeDelta: max((maxLng - minLng) * 2.1, 0.022)))
    }

    var body: some View {
        Map(position: $camera, interactionModes: [.pan, .zoom]) {
            ForEach(Array(venues.enumerated()), id: \.element.id) { i, venue in
                Annotation("", coordinate: venue.coordinate, anchor: .bottom) {
                    VStack(spacing: 6) {
                        Text("ACTIVE")
                            .font(.system(size: 11, weight: .thin))
                            .kerning(2.5)
                            .padding(.leading, 2.5) // optical: kerning trails the last glyph
                            .foregroundStyle(.white.opacity(0.92))
                            .shadow(color: .black.opacity(0.6), radius: 3)
                        pulseDot(index: i)
                    }
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted,
                            pointsOfInterest: .excludingAll, showsTraffic: false))
        .mapControlVisibility(.hidden)
        .overlay(edgeFades.allowsHitTesting(false))
        .onAppear {
            camera = .region(fitRegion)
            pulsing = true
        }
    }

    /// The map melts into the page — no hard edges top or bottom.
    private var edgeFades: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [Ink.top, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 70)
            Spacer(minLength: 0)
            LinearGradient(colors: [.clear, Ink.top], startPoint: .top, endPoint: .bottom)
                .frame(height: 70)
        }
    }

    private func pulseDot(index: Int) -> some View {
        let home = index == 0
        let core: CGFloat = home ? 9 : 6.5
        return ZStack {
            // Pulse ring — staggered so venues breathe out of phase.
            Circle()
                .stroke(Ink.glow.opacity(0.7), lineWidth: 1.4)
                .frame(width: core + 8, height: core + 8)
                .scaleEffect(pulsing ? 3.1 : 1)
                .opacity(pulsing ? 0 : 0.9)
                .animation(
                    .easeOut(duration: 2.1)
                        .repeatForever(autoreverses: false)
                        .delay(Double(index) * 0.55),
                    value: pulsing
                )
            Circle()
                .fill(Ink.glow.opacity(home ? 0.6 : 0.45))
                .frame(width: core + 12, height: core + 12)
                .blur(radius: 7)
            Circle()
                .fill(.white)
                .frame(width: core, height: core)
                .shadow(color: Ink.glow.opacity(0.8), radius: 4)
        }
        .frame(width: 44, height: 44) // stable annotation footprint for the pulse
    }
}

// MARK: - Share card (rendered to an image, never shown live)

/// Fixed-size 4:5-ish visual for the share sheet. Plain colors and
/// gradients only — materials don't survive ImageRenderer.
struct PassportShareCard: View {
    let displayName: String
    let stats: PassportStats
    let periodLabel: String
    let memberSince: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text("\(passportBrand.uppercased()) PASSPORT")
                    .font(.caption.weight(.semibold))
                    .kerning(1.6)
                    .foregroundStyle(.white.opacity(0.62))
                Spacer()
                ZStack {
                    Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1)
                        .frame(width: 22, height: 22)
                    Circle().fill(Ink.glow.opacity(0.9))
                        .frame(width: 5, height: 5)
                }
            }

            Text(displayName)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 22)
            Text(sinceLine)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.55))
                .padding(.top, 2)

            RouteMotif(venueIds: stats.venueIds, dim: stats.sessions == 0)
                .frame(height: 96)
                .padding(.vertical, 18)

            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 12) {
                    stat("\(stats.sessions)", "Sessions")
                    stat(stats.activeLabel, "Active time")
                }
                HStack(spacing: 12) {
                    stat("\(stats.places)", "Places played")
                    stat("\(stats.people)", "People connected")
                }
            }

            Spacer(minLength: 20)
            MRZStrip(name: displayName, stats: stats, memberSince: memberSince)
        }
        .padding(26)
        .frame(width: 360, height: 480, alignment: .topLeading)
        .background {
            ZStack {
                Ink.gradient
                RadialGradient(colors: [Ink.glow.opacity(0.16), .clear],
                               center: .init(x: 0.85, y: 0.08),
                               startRadius: 0, endRadius: 300)
            }
        }
    }

    private var sinceLine: String {
        var parts = [periodLabel]
        if let memberSince {
            parts.append("Member since \(memberSince.formatted(.dateTime.month(.abbreviated).year()))")
        }
        return parts.joined(separator: " · ")
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
            Text(label.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .kerning(0.8)
                .foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
