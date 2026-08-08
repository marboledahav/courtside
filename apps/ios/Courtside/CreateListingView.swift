import SwiftUI
import CoreLocation

/// Step one of the create flow: what is being set up. Picking a row
/// opens the full form prefilled for that intent. The model has no
/// demand/supply axis yet, so each intent maps to the nearest
/// ListingType; "find a coach" posts read as availability for now.
enum CreateIntent: Hashable {
    case play, findCoach, offer

    var formTitle: String {
        switch self {
        case .play: "Play with someone"
        case .findCoach: "Find a coach"
        case .offer: "Offer a session"
        }
    }
    var prefillType: ListingType {
        switch self {
        case .play: .freeHit
        case .findCoach: .lesson
        case .offer: .paidHit
        }
    }
}

/// The medium-height first card of the create flow — dashboard-style
/// header (27pt title + profile avatar, no close button; the tab bar is
/// the way out), then three intent rows in the search card's browse-row
/// style (flat, text-aligned, no backgrounds).
struct CreateChooserCard: View {
    let onPick: (CreateIntent) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    Text("Get on court")
                        .font(.system(size: 27, weight: .bold))
                    Spacer()
                    ProfileAvatarMenu()
                }
                // Explicit break: the natural wrap point differs between
                // the mid and full pane widths, which makes the last words
                // reflow while the card is dragged.
                Text("Play with someone, request training,\nor offer your time.")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color(.secondaryLabel))
                    // Keep both lines when the pane is squeezed (peek):
                    // clip below like the dashboard, don't re-truncate.
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 5)

            VStack(alignment: .leading, spacing: 0) {
                intentRow(icon: "figure.tennis",
                          "Play with someone",
                          subtitle: "Post a free hit, match, or practice window.") {
                    onPick(.play)
                }
                intentRow(icon: "graduationcap",
                          "Find a coach or paid partner",
                          subtitle: "Request a lesson, training, or paid hit.") {
                    onPick(.findCoach)
                }
                intentRow(icon: "banknote",
                          "Offer a session",
                          subtitle: "List coaching, training, or paid playing time.") {
                    onPick(.offer)
                }
            }
            .padding(.top, 16)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
    }

    private func intentRow(icon: String, _ title: String, subtitle: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 21))
                    .foregroundStyle(.primary)
                    .frame(width: 28)
                // No Spacer here: its two extra HStack gaps cost 20pt,
                // and the pane is 18pt narrower at mid than at full — the
                // longest subtitle must fit at natural size at BOTH widths
                // or the scale factor re-solves live during the drag.
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(title)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.92)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Color(.secondaryLabel))
                        .lineLimit(1)
                        .minimumScaleFactor(0.92)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(.tertiaryLabel))
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The under-30-seconds create flow. Defaults are chosen so the fastest
/// path is: pick type -> pick court -> Publish.
struct CreateListingView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    let courts: [Court]
    var prefillCourt: Court?
    var areaCenter: CLLocationCoordinate2D
    var prefillType: ListingType?
    /// In-card mode: no NavigationStack, header row with a close button,
    /// and completion reported via onClose instead of dismiss.
    var embedded = false
    var title = "Post availability"
    /// Present when the form was reached from the intent chooser.
    var onBack: (() -> Void)? = nil
    var onClose: (() -> Void)? = nil

    @State private var type: ListingType = .freeHit
    @State private var day = Calendar.current.startOfDay(for: .now.addingTimeInterval(86400))
    @State private var startTime = Date()
    @State private var endTime = Date()
    @State private var durationMin = 90
    @State private var mode: LocationMode = .fixedCourt
    @State private var courtId: UUID?
    @State private var optionIds: Set<UUID> = []
    @State private var radiusM: Double = 3000
    @State private var levelMin = 3.0
    @State private var levelMax = 4.5
    @State private var priceDollars = ""
    @State private var descriptionText = ""
    @State private var busy = false
    @State private var error: String?

    private let levels = stride(from: 1.0, through: 7.0, by: 0.5).map { $0 }

    var body: some View {
        if embedded {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    if let onBack {
                        Button(action: onBack) {
                            Image(systemName: "chevron.backward")
                                .font(.system(size: 21, weight: .semibold))
                                .foregroundStyle(.primary)
                        }
                        .accessibilityLabel("Back")
                    }
                    Text(title)
                        .font(.system(size: 27, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer()
                    Button {
                        onClose?()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Color(.tertiaryLabel))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 2)
                formContent
                    .scrollContentBackground(.hidden)
                    .contentMargins(.bottom, 90, for: .scrollContent)
            }
        } else {
            NavigationStack {
                formContent
                    .navigationTitle("Post availability")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Cancel") { dismiss() }
                        }
                    }
            }
            .tint(Theme.accent)
        }
    }

    private var formContent: some View {
            Form {
                Section {
                    Picker("Type", selection: $type) {
                        ForEach(ListingType.allCases) { t in Text(t.label).tag(t) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    if type == .paidHit || type == .lesson {
                        Text("Paid sessions need a price. Payouts arrive after launch — for now this is a listed price.")
                    }
                }

                Section("When") {
                    DatePicker("Day", selection: $day, in: Date.now..., displayedComponents: .date)
                    DatePicker("From", selection: $startTime, displayedComponents: .hourAndMinute)
                    DatePicker("Until", selection: $endTime, displayedComponents: .hourAndMinute)
                    Picker("Session length", selection: $durationMin) {
                        ForEach([60, 90, 120], id: \.self) { Text("\($0) min").tag($0) }
                    }
                }

                Section("Where") {
                    Picker("Location", selection: $mode) {
                        ForEach(LocationMode.allCases) { m in Text(m.label).tag(m) }
                    }
                    .pickerStyle(.segmented)

                    switch mode {
                    case .fixedCourt:
                        Picker("Court", selection: $courtId) {
                            Text("Choose…").tag(UUID?.none)
                            ForEach(courts) { c in Text(c.name).tag(UUID?.some(c.id)) }
                        }
                    case .courtOptions:
                        ForEach(courts) { c in
                            Button {
                                if optionIds.contains(c.id) { optionIds.remove(c.id) }
                                else { optionIds.insert(c.id) }
                            } label: {
                                HStack {
                                    Text(c.name).foregroundStyle(.primary)
                                    Spacer()
                                    if optionIds.contains(c.id) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Theme.accent)
                                    }
                                }
                            }
                        }
                    case .flexibleArea:
                        VStack(alignment: .leading) {
                            Text("Travel radius: \(String(format: "%.1f", radiusM / 1000)) km")
                                .font(.subheadline)
                            Slider(value: $radiusM, in: 1000...15000, step: 500)
                        }
                        Text("Centered on the map area you were viewing. Your exact point is never shown — others see an approximate area.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Player level") {
                    Picker("From", selection: $levelMin) {
                        ForEach(levels, id: \.self) { Text($0.asNtrp).tag($0) }
                    }
                    Picker("To", selection: $levelMax) {
                        ForEach(levels, id: \.self) { Text($0.asNtrp).tag($0) }
                    }
                }

                if type != .freeHit {
                    Section("Price") {
                        HStack {
                            Text("$")
                            TextField("40", text: $priceDollars)
                                .keyboardType(.numberPad)
                        }
                    }
                }

                Section("Notes (optional)") {
                    TextField("Anything players should know…",
                              text: $descriptionText, axis: .vertical)
                        .lineLimit(2...4)
                }

                if let error {
                    Section { Text(error).foregroundStyle(.red).font(.footnote) }
                }

                Section {
                    Button(action: publish) {
                        HStack {
                            Spacer()
                            if busy { ProgressView() } else { Text("Publish").bold() }
                            Spacer()
                        }
                    }
                    .disabled(busy || !valid)
                }
            }
            .onAppear(perform: applyDefaults)
    }

    private var valid: Bool {
        if window.end <= window.start { return false }
        switch mode {
        case .fixedCourt: if courtId == nil { return false }
        case .courtOptions: if optionIds.count < 2 { return false }
        case .flexibleArea: break
        }
        if type != .freeHit && Int(priceDollars) == nil { return false }
        return levelMax >= levelMin
    }

    private var window: (start: Date, end: Date) {
        let cal = Calendar.current
        func combine(_ time: Date) -> Date {
            let t = cal.dateComponents([.hour, .minute], from: time)
            return cal.date(bySettingHour: t.hour ?? 0, minute: t.minute ?? 0, second: 0, of: day)!
        }
        return (combine(startTime), combine(endTime))
    }

    private func applyDefaults() {
        if let prefillType { type = prefillType }
        if let prefillCourt { mode = .fixedCourt; courtId = prefillCourt.id }
        let cal = Calendar.current
        startTime = cal.date(bySettingHour: 9, minute: 0, second: 0, of: .now)!
        endTime = cal.date(bySettingHour: 12, minute: 0, second: 0, of: .now)!
        if let ntrp = app.profile?.ntrp {
            levelMin = max(1.0, ntrp - 0.5)
            levelMax = min(7.0, ntrp + 0.5)
        }
    }

    private func publish() {
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await Api.createListing(.init(
                    p_type: type.rawValue,
                    p_window_start: window.start.pgString,
                    p_window_end: window.end.pgString,
                    p_duration_min: durationMin,
                    p_location_mode: mode.rawValue,
                    p_court_id: mode == .fixedCourt ? courtId : nil,
                    p_court_ids: mode == .courtOptions ? Array(optionIds) : nil,
                    p_area_lng: mode == .flexibleArea ? areaCenter.longitude : nil,
                    p_area_lat: mode == .flexibleArea ? areaCenter.latitude : nil,
                    p_area_radius_m: mode == .flexibleArea ? Int(radiusM) : nil,
                    p_level_min: levelMin,
                    p_level_max: levelMax,
                    p_price_cents: type == .freeHit ? nil : (Int(priceDollars) ?? 0) * 100,
                    p_description: descriptionText.isEmpty ? nil : descriptionText,
                    p_publish: true
                ))
                app.didWrite()
                if embedded { onClose?() } else { dismiss() }
            } catch {
                self.error = friendlyError(error)
            }
        }
    }
}
