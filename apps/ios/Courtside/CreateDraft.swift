import Foundation
import CoreLocation

// ============================================================
// The create-flow draft: one local model shared by the summary
// composer and every section editor. Nothing here talks to the
// network — the draft maps onto the create_listing RPC exactly
// once, when the user publishes.
// ============================================================

enum CreateSection: Hashable {
    case activity, availability, location, players, pricing, note, advanced
}

enum DayChoice: String, Codable {
    case today, tomorrow, pickDate, now
}

enum PlayerLevelMode: String, Codable {
    case aroundMine, any, range
}

enum BudgetMode: String, Codable, CaseIterable {
    case quote, upTo, range, fixed

    var label: String {
        switch self {
        case .quote: "Let providers quote"
        case .upTo: "Up to an amount"
        case .range: "Budget range"
        case .fixed: "Fixed budget"
        }
    }
}

enum RateMode: String, Codable, CaseIterable {
    case perHour, perSession, startingAt, discuss

    var label: String {
        switch self {
        case .perHour: "Per hour"
        case .perSession: "Per session"
        case .startingAt: "Starting at"
        case .discuss: "Discuss after request"
        }
    }
}

enum WhereMode: String, Codable {
    case oneCourt, fewCourts, anywhere
}

struct ActivityOption: Identifiable {
    let title: String
    var subtitle: String?
    var id: String { title }
}

// MARK: - Draft

struct ListingDraft: Equatable {
    var intent: CreateIntent

    // What
    var activity: String
    var activityCustom = ""

    // When
    var dayChoice: DayChoice = .today
    var day: Date                      // start of the chosen day
    var earliest: Date                 // time-of-day on `day`
    var latest: Date
    /// All-day start window (7 AM–9 PM stored in earliest/latest).
    var allDay = false
    var durations: Set<Int> = [60, 90]

    // Where
    var whereMode: WhereMode = .anywhere
    var courtId: UUID?
    var courtIds: [UUID] = []
    var centerLat: Double
    var centerLng: Double
    var radiusMiles = 6
    var areaName: String?

    var center: CLLocationCoordinate2D {
        get { .init(latitude: centerLat, longitude: centerLng) }
        set { centerLat = newValue.latitude; centerLng = newValue.longitude }
    }

    // Matching — open play
    var levelMode: PlayerLevelMode = .aroundMine
    var levelMin = 3.0
    var levelMax = 4.5
    // Matching — service request (About You)
    var aboutLevel: Double?
    var aboutBeginner = false
    var aboutNotSure = false
    var goals: [String] = []
    // Matching — provider (Suitable For)
    var suitableAny = true
    var suitableMin = 3.0
    var suitableMax = 5.0
    var newPlayersWelcome = false

    // Pricing
    var budgetMode: BudgetMode = .quote
    var budgetLoCents: Int?
    var budgetHiCents: Int?
    var rateMode: RateMode = .perHour
    var rateCents: Int?

    // Note
    var note = ""

    // More options (draft-only for now; not sent to the backend)
    var sessionFormat = "Flexible"
    var courtPreference = "Any court"
    var sessionStyle = "Either"
    var visibility = "Nearby users"
    var capacity = 1
    var courtFee = "Not specified"

    /// Set once the user touches anything, so prefill won't clobber
    /// an edited draft when the flow is reopened.
    var edited = false
}

// MARK: - Per-intent configuration

extension CreateIntent {
    var composerTitle: String {
        switch self {
        case .play: "Play with someone"
        case .findCoach: "Find a coach or paid partner"
        case .offer: "Offer a session"
        }
    }
    var composerSubtitle: String {
        switch self {
        case .play: "Tennis · Free play"
        case .findCoach: "Tennis · Open request"
        case .offer: "Tennis · Paid session"
        }
    }
    var publishLabel: String {
        switch self {
        case .play: "Post availability"
        case .findCoach: "Post request"
        case .offer: "Publish availability"
        }
    }
    var loadingLabel: String {
        switch self {
        case .play: "Posting availability…"
        case .findCoach: "Posting request…"
        case .offer: "Publishing availability…"
        }
    }
    var sections: [CreateSection] {
        switch self {
        case .play: [.activity, .availability, .location, .players, .note, .advanced]
        case .findCoach, .offer: [.activity, .availability, .location, .pricing, .players, .note, .advanced]
        }
    }
    func rowLabel(_ section: CreateSection) -> String {
        switch section {
        case .activity: "WHAT"
        case .availability: "WHEN"
        case .location: "WHERE"
        case .players:
            switch self {
            case .play: "PLAYERS"
            case .findCoach: "ABOUT YOU"
            case .offer: "SUITABLE FOR"
            }
        case .pricing: self == .findCoach ? "BUDGET" : "RATE"
        case .note: "NOTE"
        case .advanced: "MORE OPTIONS"
        }
    }
    var activityQuestion: String {
        switch self {
        case .play: "What kind of session do you want?"
        case .findCoach: "What are you looking for?"
        case .offer: "What are you offering?"
        }
    }
    var activityOptions: [ActivityOption] {
        switch self {
        case .play: [
            .init(title: "Casual hit", subtitle: "Rally, practice, or just hit around"),
            .init(title: "Match play", subtitle: "Play points, sets, or a full match"),
            .init(title: "Drill together", subtitle: "Structured repetitions with another player"),
            .init(title: "Something specific", subtitle: "Describe another kind of session"),
        ]
        case .findCoach: [
            .init(title: "Private lesson"),
            .init(title: "Paid hitting partner"),
            .init(title: "Match or strategy coaching"),
            .init(title: "Fitness or conditioning"),
            .init(title: "Group training"),
            .init(title: "Something specific"),
        ]
        case .offer: [
            .init(title: "Paid hitting session"),
            .init(title: "Private lesson"),
            .init(title: "Group lesson"),
            .init(title: "Match coaching"),
            .init(title: "Fitness or conditioning"),
            .init(title: "Something specific"),
        ]
        }
    }
    var notePlaceholder: String {
        switch self {
        case .play: "Add anything useful—what you want to work on, whether you can reserve a court, or how flexible you are."
        case .findCoach: "Describe your goals, experience, or anything a coach should know."
        case .offer: "Describe the session, your experience, and what the player can expect."
        }
    }
    var noteHint: String {
        switch self {
        case .play: "Add a short note"
        case .findCoach: "Describe what you want help with"
        case .offer: "Describe the session"
        }
    }
    var advancedHint: String {
        switch self {
        case .play: "Format, court preference, and visibility"
        case .findCoach: "Session format and court preferences"
        case .offer: "Capacity, format, court fees, and visibility"
        }
    }
}

// MARK: - Prefill

extension ListingDraft {

    /// Priority: context court → previous draft for this intent →
    /// profile → product defaults. Dates are never reused stale.
    static func prefilled(intent: CreateIntent,
                          previous: ListingDraft?,
                          court: Court?,
                          center: CLLocationCoordinate2D,
                          profile: Profile?,
                          now: Date = .now) -> ListingDraft {
        var d: ListingDraft
        if var prev = previous {
            // Reuse the user's edits, but refresh anything time-based
            // and re-apply opening context.
            if prev.day < Calendar.current.startOfDay(for: now) || !prev.edited {
                let fresh = ListingDraft.defaults(intent: intent, center: center, profile: profile, now: now)
                prev.dayChoice = fresh.dayChoice
                prev.day = fresh.day
                prev.earliest = fresh.earliest
                prev.latest = fresh.latest
            }
            d = prev
        } else {
            d = .defaults(intent: intent, center: center, profile: profile, now: now)
        }
        if let court {
            d.whereMode = .oneCourt
            d.courtId = court.id
        }
        if !d.edited { d.center = center }
        return d
    }

    static func defaults(intent: CreateIntent,
                         center: CLLocationCoordinate2D,
                         profile: Profile?,
                         now: Date) -> ListingDraft {
        let cal = Calendar.current
        let level = profile?.ntrp

        func at(_ day: Date, hour: Int, minute: Int = 0) -> Date {
            cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
        }

        var d = ListingDraft(
            intent: intent,
            activity: intent.activityOptions[0].title,
            day: cal.startOfDay(for: now),
            earliest: now,
            latest: now,
            centerLat: center.latitude,
            centerLng: center.longitude
        )

        switch intent {
        case .play:
            // Earliest = now + 30 min rounded up to the next half hour;
            // late in the evening rolls to tomorrow.
            let raw = now.addingTimeInterval(30 * 60)
            let minute = cal.component(.minute, from: raw)
            let rounded = raw.addingTimeInterval(Double((30 - minute % 30) % 30) * 60)
            // Late evening (or rounding past midnight) rolls to tomorrow.
            if cal.component(.hour, from: rounded) >= 20 || !cal.isDate(rounded, inSameDayAs: now) {
                let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
                d.dayChoice = .tomorrow
                d.day = tomorrow
                d.earliest = at(tomorrow, hour: 17)
                d.latest = at(tomorrow, hour: 20)
            } else {
                d.dayChoice = .today
                d.earliest = rounded
                d.latest = rounded.addingTimeInterval(3 * 3600)
            }
            d.durations = [60, 90]
            d.radiusMiles = 6
            if let level {
                d.levelMode = .aroundMine
                d.levelMin = max(1.0, level - 0.5)
                d.levelMax = min(7.0, level + 0.5)
            }

        case .findCoach:
            let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
            d.dayChoice = .tomorrow
            d.day = tomorrow
            d.earliest = at(tomorrow, hour: 17)
            d.latest = at(tomorrow, hour: 20)
            d.durations = [60]
            d.radiusMiles = 10
            d.budgetMode = .quote
            d.aboutLevel = level

        case .offer:
            let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
            d.dayChoice = .tomorrow
            d.day = tomorrow
            d.earliest = at(tomorrow, hour: 9)
            d.latest = at(tomorrow, hour: 13)
            d.durations = [60, 90]
            d.radiusMiles = 6
            d.suitableAny = true
            d.rateMode = .perHour
            d.rateCents = profile?.paidHitRateCents
        }
        return d
    }
}

// MARK: - Summaries

extension ListingDraft {

    private static let time = Date.FormatStyle.dateTime.hour().minute()

    var dayLabel: String {
        let cal = Calendar.current
        if dayChoice == .now { return "Available now" }
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInTomorrow(day) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    var durationLabel: String {
        let sorted = durations.sorted()
        guard let lo = sorted.first, let hi = sorted.last else { return "" }
        return lo == hi ? "\(lo) min" : "\(lo)–\(hi) min"
    }

    var whatSummary: String {
        activity == "Something specific" && !activityCustom.isEmpty ? activityCustom : activity
    }

    var whenSummary: String {
        if dayChoice == .now {
            return "Available now until \(latest.formatted(Self.time)) · \(durationLabel)"
        }
        let window = allDay
            ? "All day"
            : "\(earliest.formatted(Self.time))–\(latest.formatted(Self.time))"
        return "\(dayLabel) · \(window) · \(durationLabel)"
    }

    func whereSummary(courts: [Court]) -> String {
        switch whereMode {
        case .oneCourt:
            guard let courtId, let c = courts.first(where: { $0.id == courtId }) else {
                return "Choose a court"
            }
            return c.name
        case .fewCourts:
            guard let firstId = courtIds.first,
                  let c = courts.first(where: { $0.id == firstId }) else {
                return "Choose courts"
            }
            let extra = courtIds.count - 1
            return extra > 0 ? "\(c.name) + \(extra) court\(extra == 1 ? "" : "s")" : c.name
        case .anywhere:
            return "Near \(areaName ?? "this area") · within \(radiusMiles) mi"
        }
    }

    var matchingSummary: String {
        switch intent {
        case .play:
            switch levelMode {
            case .aroundMine: return "Around my level · \(levelMin.asNtrp)–\(levelMax.asNtrp)"
            case .any: return "Any level"
            case .range: return "Players rated \(levelMin.asNtrp)–\(levelMax.asNtrp)"
            }
        case .findCoach:
            var head: String
            if aboutBeginner { head = "Beginner" }
            else if aboutNotSure || aboutLevel == nil { head = "Level not sure" }
            else { head = "\(aboutLevel!.asNtrp) · \(levelWord(aboutLevel!))" }
            if !goals.isEmpty { head = "\(head.split(separator: " · ").first ?? "") · \(goals.prefix(2).joined(separator: " and "))" }
            return head
        case .offer:
            if suitableAny {
                return newPlayersWelcome ? "Any level · New players welcome" : "Any level"
            }
            let range = "Players rated \(suitableMin.asNtrp)–\(suitableMax.asNtrp)"
            return newPlayersWelcome ? "\(suitableMin.asNtrp)–\(suitableMax.asNtrp) · New players welcome" : range
        }
    }

    private func levelWord(_ l: Double) -> String {
        switch l {
        case ..<3.0: "Beginner"
        case ..<4.5: "Intermediate"
        default: "Advanced"
        }
    }

    var pricingSummary: String {
        switch intent {
        case .play: return "Free"
        case .findCoach:
            switch budgetMode {
            case .quote: return "Let providers quote"
            case .upTo: return budgetHiCents.map { "Up to \($0.asPrice)" } ?? "Set a budget"
            case .range:
                if let lo = budgetLoCents, let hi = budgetHiCents { return "\(lo.asPrice)–\(hi.asPrice)" }
                return "Set a budget"
            case .fixed: return budgetHiCents.map { "\($0.asPrice) fixed" } ?? "Set a budget"
            }
        case .offer:
            switch rateMode {
            case .perHour: return rateCents.map { "\($0.asPrice) per hour" } ?? "Set a rate"
            case .perSession:
                guard let rateCents else { return "Set a rate" }
                if durations.count == 1, let m = durations.first {
                    return "\(rateCents.asPrice) per \(m)-minute session"
                }
                return "\(rateCents.asPrice) per session"
            case .startingAt: return rateCents.map { "Starting at \($0.asPrice)" } ?? "Set a rate"
            case .discuss: return "Price discussed after request"
            }
        }
    }

    var noteSummary: String? {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.components(separatedBy: .newlines).first
    }
}

// MARK: - Validation + publish

struct CreateIssue {
    let section: CreateSection
    let message: String
    let buttonLabel: String
}

extension ListingDraft {

    /// First blocking problem, or nil when the draft is publishable.
    func firstIssue(now: Date = .now) -> CreateIssue? {
        if activity.isEmpty {
            return .init(section: .activity, message: "Pick what this session is.",
                         buttonLabel: "Choose an activity to continue")
        }
        if durations.isEmpty {
            return .init(section: .availability, message: "Pick at least one session length.",
                         buttonLabel: "Choose a time to continue")
        }
        if resolvedWindowEnd(now: now) <= now {
            return .init(section: .availability, message: "This window has already passed — pick a future time.",
                         buttonLabel: "Choose a time to continue")
        }
        switch whereMode {
        case .oneCourt where courtId == nil:
            return .init(section: .location, message: "Pick the court for this session.",
                         buttonLabel: "Choose a court to continue")
        case .fewCourts where courtIds.count < 2:
            return .init(section: .location, message: "Pick at least two courts that work.",
                         buttonLabel: "Choose courts to continue")
        default: break
        }
        if intent == .findCoach, budgetMode != .quote,
           budgetHiCents == nil || budgetHiCents == 0 {
            return .init(section: .pricing, message: "Enter a budget amount, or let providers quote.",
                         buttonLabel: "Set a budget to continue")
        }
        if intent == .offer, rateMode != .discuss,
           rateCents == nil || rateCents == 0 {
            return .init(section: .pricing, message: "Enter a rate, or choose “Discuss after request”.",
                         buttonLabel: "Set a rate to continue")
        }
        return nil
    }

    func resolvedWindowStart(now: Date = .now) -> Date {
        dayChoice == .now ? now : earliest
    }

    /// The DB window includes play time: latest start + longest length.
    func resolvedWindowEnd(now: Date = .now) -> Date {
        latest.addingTimeInterval(Double(durations.max() ?? 60) * 60)
    }

    var listingType: ListingType {
        switch intent {
        case .play: return .freeHit
        case .findCoach:
            return activity == "Paid hitting partner" ? .paidHit : .lesson
        case .offer:
            return activity == "Paid hitting session" ? .paidHit : .lesson
        }
    }

    private var publishLevels: (min: Double?, max: Double?) {
        switch intent {
        case .play:
            switch levelMode {
            case .any: return (nil, nil)
            case .aroundMine, .range: return (levelMin, levelMax)
            }
        case .findCoach:
            if aboutBeginner { return (1.0, 2.5) }
            if aboutNotSure || aboutLevel == nil { return (nil, nil) }
            let l = aboutLevel!
            return (max(1.0, l - 0.5), min(7.0, l + 0.5))
        case .offer:
            return suitableAny ? (nil, nil) : (suitableMin, suitableMax)
        }
    }

    private var publishPriceCents: Int? {
        switch intent {
        case .play: return nil
        case .findCoach:
            switch budgetMode {
            case .quote: return nil
            case .upTo, .fixed, .range: return budgetHiCents
            }
        case .offer:
            return rateMode == .discuss ? nil : rateCents
        }
    }

    private var publishDescription: String? {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(500))
    }

    func rpcParams(now: Date = .now) -> Api.CreateListingParams {
        let levels = publishLevels
        let mode: LocationMode = switch whereMode {
        case .oneCourt: .fixedCourt
        case .fewCourts: .courtOptions
        case .anywhere: .flexibleArea
        }
        return .init(
            p_type: listingType.rawValue,
            p_window_start: resolvedWindowStart(now: now).pgString,
            p_window_end: resolvedWindowEnd(now: now).pgString,
            p_duration_min: durations.max() ?? 60,
            p_location_mode: mode.rawValue,
            p_court_id: mode == .fixedCourt ? courtId : nil,
            p_court_ids: mode == .courtOptions ? courtIds : nil,
            p_area_lng: mode == .flexibleArea ? center.longitude : nil,
            p_area_lat: mode == .flexibleArea ? center.latitude : nil,
            p_area_radius_m: mode == .flexibleArea ? Int(Double(radiusMiles) * 1609.34) : nil,
            p_level_min: levels.min,
            p_level_max: levels.max,
            p_price_cents: publishPriceCents,
            p_description: publishDescription,
            p_publish: true
        )
    }
}

// MARK: - Shared price label

/// Null price means "Free" only for free hits; paid types without a
/// price are quote-mode listings.
func priceLabel(type: ListingType, priceCents: Int?) -> String {
    if let priceCents { return priceCents.asPrice }
    return type == .freeHit ? "Free" : "Quote"
}
