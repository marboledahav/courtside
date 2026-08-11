import SwiftUI
import MapKit

// ============================================================
// Court page — AllTrails pattern, no system sheet. Tapping a
// marker floats a preview card over the map; pulling the card
// up (or tapping it) grows the SAME view into an edge-to-edge
// full page: picture on top, white surface underneath.
//
// Facts render as four fixed tiles (Setting / Lights / Access /
// Surface); a null column admits "Unreliable info" instead of
// silently disappearing. Weather is today's hourly graphic —
// temperature bars over a wind-per-hour row — from Open-Meteo
// (keyless; WeatherKit needs a provisioning capability we
// haven't set up). Weather failures collapse quietly.
// ============================================================

struct CourtPageOverlay: View {
    let court: Court
    let allListings: [MapListing]
    let onClose: () -> Void
    let onPostHere: () -> Void

    @State private var expanded = false
    @State private var weather: CourtWeather?
    @State private var weatherFailed = false

    private var listingsHere: [MapListing] {
        allListings.filter { $0.courtId == court.id }
    }

    var body: some View {
        // The GeometryReader stays inside the safe area so its insets
        // are real; only the content ignores them to reach the edges.
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                // Focus scrim while the card floats; tapping the map
                // away dismisses, like deselecting the marker.
                Color.black.opacity(expanded ? 0 : 0.25)
                    .allowsHitTesting(!expanded)
                    .onTapGesture { onClose() }

                VStack(spacing: 0) {
                    if !expanded { Spacer(minLength: 0) }
                    page(safeTop: geo.safeAreaInsets.top,
                         safeBottom: geo.safeAreaInsets.bottom)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .ignoresSafeArea()
        }
        .task(id: court.id) {
            do {
                weather = try await WeatherService.today(lat: court.lat, lng: court.lng)
            } catch {
                weatherFailed = true
            }
        }
    }

    // MARK: One hierarchy, two shapes

    private func page(safeTop: CGFloat, safeBottom: CGFloat) -> some View {
        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    hero(safeTop: safeTop)

                    VStack(alignment: .leading, spacing: expanded ? 24 : 6) {
                        header
                        if expanded {
                            factTiles
                            weatherSection
                            availableSection
                            notesSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, expanded ? 20 : 12)
                    .padding(.bottom, 16)
                }
            }
            .scrollDisabled(!expanded)

            actionRow
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, expanded ? safeBottom + 2 : 14)
                .background(expanded ? AnyShapeStyle(.thinMaterial) : AnyShapeStyle(.clear))
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: expanded ? 0 : 28, style: .continuous))
        .shadow(color: .black.opacity(expanded ? 0 : 0.22), radius: 22, y: 6)
        .frame(height: expanded ? nil : 318)
        .padding(.horizontal, expanded ? 0 : 12)
        .padding(.bottom, expanded ? 0 : max(safeBottom, 12))
        .overlay(alignment: .topTrailing) {
            closeButton
                .padding(.top, expanded ? safeTop + 6 : 24)
                .padding(.trailing, expanded ? 16 : 24)
        }
        .contentShape(Rectangle())
        .onTapGesture { if !expanded { expand() } }
        .gesture(
            DragGesture(minimumDistance: 15)
                .onEnded { value in
                    if !expanded && value.translation.height < -40 { expand() }
                }
        )
    }

    private func expand() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
            expanded = true
        }
    }

    // MARK: Hero

    private func hero(safeTop: CGFloat) -> some View {
        SatelliteImage(coordinate: court.coordinate)
            .frame(height: expanded ? 300 + safeTop : 150)
            .frame(maxWidth: .infinity)
            .clipped()
            .overlay(alignment: .top) {
                // Pull-up affordance while the card floats.
                if !expanded {
                    Capsule()
                        .fill(.white.opacity(0.85))
                        .frame(width: 36, height: 5)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                        .padding(.top, 8)
                }
            }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(court.name)
                .font(.system(size: expanded ? 28 : 20, weight: .bold))
                .lineLimit(expanded ? nil : 1)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                if let address = court.address {
                    Text(address)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let n = court.courtCount {
                    Text("·  \(n) court\(n == 1 ? "" : "s")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            HStack(spacing: 8) {
                if court.activeListingCount > 0 {
                    Text("\(court.activeListingCount) open now")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Theme.accent.opacity(0.12), in: Capsule())
                        .foregroundStyle(Theme.accent)
                }
                if !expanded, let w = weather {
                    HStack(spacing: 4) {
                        Image(systemName: w.symbol)
                            .symbolRenderingMode(.multicolor)
                            .font(.caption)
                        Text("\(Int(w.temperature.rounded()))° \(w.label)")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Color(.systemGray6), in: Capsule())
                }
            }
            .padding(.top, 3)
        }
    }

    // MARK: Fact tiles — always four; nulls admit it.

    private var facts: [(icon: String, label: String, value: String?)] {
        [
            ("sun.max", "Setting", court.indoor.map { $0 ? "Indoor" : "Outdoor" }),
            ("lightbulb", "Lights", court.lights.map { $0 ? "Lit at night" : "No lights" }),
            ("figure.walk", "Access", court.access?.capitalized),
            ("sportscourt", "Surface", court.surface?.capitalized),
        ]
    }

    private var factTiles: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())],
                  spacing: 10) {
            ForEach(facts, id: \.label) { fact in
                HStack(spacing: 10) {
                    Image(systemName: fact.value == nil ? "questionmark.circle" : fact.icon)
                        .font(.system(size: 17))
                        .foregroundStyle(fact.value == nil ? Color(.tertiaryLabel) : Theme.accent)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(fact.value ?? "Unreliable info")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(fact.value == nil ? .secondary : .primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(fact.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    // MARK: Weather — today, hourly bars over wind.

    @ViewBuilder
    private var weatherSection: some View {
        if !weatherFailed {
            VStack(alignment: .leading, spacing: 12) {
                Text("Today at this court")
                    .font(.system(size: 20, weight: .semibold))

                if let w = weather {
                    HStack(spacing: 10) {
                        Image(systemName: w.symbol)
                            .font(.system(size: 26))
                            .symbolRenderingMode(.multicolor)
                        Text(w.label)
                            .font(.system(size: 17, weight: .semibold))
                        Spacer()
                        Text("\(Int(w.temperature.rounded()))°")
                            .font(.system(size: 30, weight: .light, design: .rounded))
                        Text("H \(Int(w.high.rounded()))° L \(Int(w.low.rounded()))°")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    HourlyWeatherGraph(hours: w.hours)
                } else {
                    HStack {
                        ProgressView()
                        Text("Checking conditions…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 24)
                }
            }
        }
    }

    // MARK: Available here

    @ViewBuilder
    private var availableSection: some View {
        if !listingsHere.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Available here")
                    .font(.system(size: 20, weight: .semibold))
                    .padding(.bottom, 4)
                ForEach(Array(listingsHere.enumerated()), id: \.element.id) { index, l in
                    if index > 0 {
                        Rectangle()
                            .fill(Color(.separator))
                            .frame(height: 0.5)
                    }
                    HStack(spacing: 12) {
                        TypeBadge(type: l.type)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.ownerName)
                                .font(.subheadline.weight(.medium))
                            Text(l.windowStart, format: .dateTime.weekday().hour().minute())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        if let p = l.priceCents {
                            Text(p.asPrice).font(.system(size: 17, weight: .semibold))
                        }
                    }
                    .frame(minHeight: 56)
                }
            }
        }
    }

    @ViewBuilder
    private var notesSection: some View {
        if let notes = court.notes, !notes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Good to know")
                    .font(.system(size: 20, weight: .semibold))
                Text(notes)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Chrome

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(.black.opacity(0.42), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }

    private var actionRow: some View {
        HStack(spacing: 12) {
            Button(action: onPostHere) {
                Text("Create a session here")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Theme.forest, in: Capsule())
            }
            .buttonStyle(.plain)

            Button {
                UIApplication.shared.open(
                    URL(string: "https://maps.apple.com/?daddr=\(court.lat),\(court.lng)")!)
            } label: {
                Image(systemName: "arrow.turn.up.right")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 52, height: 52)
                    .background(Color(.systemGray6), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Directions")
        }
    }
}

// MARK: - Hourly graph (temperature bars, wind row beneath)

private struct HourlyWeatherGraph: View {
    let hours: [CourtWeather.Hour]

    var body: some View {
        if hours.isEmpty {
            EmptyView()
        } else {
            let temps = hours.map(\.temperature)
            let lo = temps.min() ?? 0
            let hi = temps.max() ?? 1
            let span = max(hi - lo, 1)

            VStack(spacing: 0) {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(hours) { hour in
                        VStack(spacing: 5) {
                            Text("\(Int(hour.temperature.rounded()))°")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Capsule()
                                .fill(Theme.forestGradient)
                                .frame(width: 7,
                                       height: 22 + (hour.temperature - lo) / span * 42)
                            Text(hour.label)
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }

                Rectangle()
                    .fill(Color(.separator))
                    .frame(height: 0.5)
                    .padding(.vertical, 8)

                HStack(spacing: 0) {
                    ForEach(hours) { hour in
                        Text("\(Int(hour.windMph.rounded()))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                Text("wind, mph")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)
            }
        }
    }
}

// MARK: - Satellite imagery (court "photo" until real photos exist)

private struct SatelliteImage: View {
    let coordinate: CLLocationCoordinate2D
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geo in
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Rectangle()
                        .fill(Theme.forestGradient)
                        .overlay(ProgressView().tint(.white))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .task(id: "\(coordinate.latitude),\(coordinate.longitude)") {
            let options = MKMapSnapshotter.Options()
            options.region = MKCoordinateRegion(
                center: coordinate,
                latitudinalMeters: 240, longitudinalMeters: 240)
            options.size = CGSize(width: 820, height: 620)
            options.mapType = .satellite
            let snap = try? await MKMapSnapshotter(options: options).start()
            image = snap?.image
        }
    }
}

// MARK: - Weather (Open-Meteo, WMO weather codes)

struct CourtWeather {
    struct Hour: Identifiable {
        let id: Int          // hour of day, 0–23
        let temperature: Double
        let windMph: Double

        var label: String {
            let h = id % 12 == 0 ? 12 : id % 12
            return "\(h)\(id < 12 ? "a" : "p")"
        }
    }

    let temperature: Double   // °F
    let high: Double
    let low: Double
    let code: Int
    let isDay: Bool
    let hours: [Hour]

    var symbol: String {
        switch code {
        case 0, 1: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 80...82: isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    var label: String {
        switch code {
        case 0: "Clear"
        case 1: "Mostly clear"
        case 2: "Partly cloudy"
        case 3: "Overcast"
        case 45, 48: "Foggy"
        case 51...57: "Drizzle"
        case 61...67: "Rain"
        case 71...77, 85, 86: "Snow"
        case 80...82: "Showers"
        case 95...99: "Thunderstorms"
        default: "—"
        }
    }
}

enum WeatherService {
    private struct Response: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let weather_code: Int
            let is_day: Int
        }
        struct Daily: Decodable {
            let temperature_2m_max: [Double]
            let temperature_2m_min: [Double]
        }
        struct Hourly: Decodable {
            let time: [String]
            let temperature_2m: [Double]
            let wind_speed_10m: [Double]
        }
        let current: Current
        let daily: Daily
        let hourly: Hourly
    }

    static func today(lat: Double, lng: Double) async throws -> CourtWeather {
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        comps.queryItems = [
            .init(name: "latitude", value: String(lat)),
            .init(name: "longitude", value: String(lng)),
            .init(name: "current", value: "temperature_2m,weather_code,is_day"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            .init(name: "hourly", value: "temperature_2m,wind_speed_10m"),
            .init(name: "temperature_unit", value: "fahrenheit"),
            .init(name: "wind_speed_unit", value: "mph"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "1"),
        ]
        let (data, _) = try await URLSession.shared.data(from: comps.url!)
        let r = try JSONDecoder().decode(Response.self, from: data)

        // Court-local hours: "2026-08-10T15:00" → 15. Show the playable
        // day from now on; late evenings keep the afternoon for context.
        let hourOfDay: (String) -> Int? = { time in
            time.split(separator: "T").last
                .flatMap { $0.split(separator: ":").first }
                .flatMap { Int($0) }
        }
        var hours: [CourtWeather.Hour] = []
        for (i, time) in r.hourly.time.enumerated() {
            guard let h = hourOfDay(time),
                  i < r.hourly.temperature_2m.count,
                  i < r.hourly.wind_speed_10m.count
            else { continue }
            hours.append(.init(id: h,
                               temperature: r.hourly.temperature_2m[i],
                               windMph: r.hourly.wind_speed_10m[i]))
        }
        let nowHour = Calendar.current.component(.hour, from: .now)
        let ahead = hours.filter { $0.id >= min(nowHour, 13) }.prefix(10)

        return CourtWeather(
            temperature: r.current.temperature_2m,
            high: r.daily.temperature_2m_max.first ?? r.current.temperature_2m,
            low: r.daily.temperature_2m_min.first ?? r.current.temperature_2m,
            code: r.current.weather_code,
            isDay: r.current.is_day == 1,
            hours: Array(ahead)
        )
    }
}
