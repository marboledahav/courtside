import Foundation

// ============================================================
// Mirrors supabase/migrations/20260810000006_reviews.sql — the
// review + coach-profile schema. Same rule as Models.swift: keep
// every row mirror for that migration in THIS file so drift is
// obvious. Explicit CodingKeys map snake_case columns.
// ============================================================

// MARK: - Enums

enum ReviewStatus: String, Codable {
    case draft, submitted, published, hidden, rejected
    case pendingModeration = "pending_moderation"
}

enum OutcomeKind: String, Codable, CaseIterable {
    case completedAsPlanned = "completed_as_planned"
    case completedWithChanges = "completed_with_changes"
    case didNotHappen = "did_not_happen"
    case needsHelp = "needs_help"
}

enum WouldBookAgain: String, Codable, CaseIterable, Identifiable {
    case yes, maybe, no
    var id: String { rawValue }
    var label: String {
        switch self {
        case .yes: "Yes"
        case .maybe: "Maybe"
        case .no: "No"
        }
    }
}

enum ReviewSort: String, CaseIterable, Identifiable {
    case mostRecent, highestRated, lowestRated
    var id: String { rawValue }
    var label: String {
        switch self {
        case .mostRecent: "Most recent"
        case .highestRated: "Highest rated"
        case .lowestRated: "Lowest rated"
        }
    }
}

// MARK: - Coach profile (coach_profiles view)

struct CoachProfile: Codable, Identifiable, Hashable {
    let id: UUID
    let displayName: String
    let avatarUrl: String?
    let homeAreaLabel: String?
    let ntrp: Double?
    let bio: String?
    let offersPaidHits: Bool
    let offersLessons: Bool
    let paidHitRateCents: Int?
    let lessonRateCents: Int?
    let memberSince: Date?
    let specialties: [String]?
    let beginnerFriendly: Bool?
    let levelMin: Double?
    let levelMax: Double?
    let focus: String?
    let reviewCount: Int?
    let avgRating: Double?
    let star5: Int?
    let star4: Int?
    let star3: Int?
    let star2: Int?
    let star1: Int?
    let topTags: [String]?
    let completedPaidSessions: Int
    let medianResponseMinutes: Int?

    /// "Tennis coach" when they teach, otherwise a paid hitting partner.
    var roleLabel: String { offersLessons ? "Tennis coach" : "Hitting partner" }

    var publishedReviewCount: Int { reviewCount ?? 0 }
    var starDistribution: [Int] { [star5 ?? 0, star4 ?? 0, star3 ?? 0, star2 ?? 0, star1 ?? 0] }

    /// "Responds in about 1 hour" — only when the backend had enough
    /// request data to compute it honestly.
    var responseTimeLabel: String? {
        guard let m = medianResponseMinutes else { return nil }
        switch m {
        case ..<50: return "Responds in about \(max(5, (m + 4) / 5 * 5)) minutes"
        case ..<90: return "Responds in about 1 hour"
        case ..<(60 * 24): return "Responds in about \(Int((Double(m) / 60).rounded())) hours"
        default: return "Responds in about \(Int((Double(m) / 60 / 24).rounded())) days"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, ntrp, bio, focus, specialties
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
        case homeAreaLabel = "home_area_label"
        case offersPaidHits = "offers_paid_hits"
        case offersLessons = "offers_lessons"
        case paidHitRateCents = "paid_hit_rate_cents"
        case lessonRateCents = "lesson_rate_cents"
        case memberSince = "member_since"
        case beginnerFriendly = "beginner_friendly"
        case levelMin = "level_min"
        case levelMax = "level_max"
        case reviewCount = "review_count"
        case avgRating = "avg_rating"
        case star5, star4, star3, star2, star1
        case topTags = "top_tags"
        case completedPaidSessions = "completed_paid_sessions"
        case medianResponseMinutes = "median_response_minutes"
    }
}

// MARK: - Services (services table)

struct CoachService: Codable, Identifiable, Hashable {
    let id: UUID
    let ownerId: UUID
    let listingType: ListingType
    let name: String
    let summary: String?
    let details: String?
    let durationMin: Int
    let durationMaxMin: Int?
    let priceCents: Int?
    let priceIsStarting: Bool
    let levelsLabel: String?
    let courtFeePolicy: String?
    let active: Bool
    let sortOrder: Int

    var durationLabel: String {
        if let hi = durationMaxMin, hi != durationMin { return "\(durationMin)–\(hi) min" }
        return "\(durationMin) min"
    }
    var priceLabel: String {
        guard let priceCents else { return "Quote" }
        return priceIsStarting ? "From \(priceCents.asPrice)" : priceCents.asPrice
    }

    enum CodingKeys: String, CodingKey {
        case id, name, summary, details, active
        case ownerId = "owner_id"
        case listingType = "listing_type"
        case durationMin = "duration_min"
        case durationMaxMin = "duration_max_min"
        case priceCents = "price_cents"
        case priceIsStarting = "price_is_starting"
        case levelsLabel = "levels_label"
        case courtFeePolicy = "court_fee_policy"
        case sortOrder = "sort_order"
    }
}

/// Editable form state for a provider's own service rows.
struct ServiceDraft {
    var id: UUID?
    var listingType: ListingType = .lesson
    var name = ""
    var summary = ""
    var details = ""
    var durationMin = 60
    var durationMaxMin: Int?
    var priceCents: Int?
    var priceIsStarting = false
    var levelsLabel = ""
    var courtFeePolicy = ""
    var active = true
    var sortOrder = 0

    init() {}

    init(_ service: CoachService) {
        id = service.id
        listingType = service.listingType
        name = service.name
        summary = service.summary ?? ""
        details = service.details ?? ""
        durationMin = service.durationMin
        durationMaxMin = service.durationMaxMin
        priceCents = service.priceCents
        priceIsStarting = service.priceIsStarting
        levelsLabel = service.levelsLabel ?? ""
        courtFeePolicy = service.courtFeePolicy ?? ""
        active = service.active
        sortOrder = service.sortOrder
    }
}

// MARK: - Places (coach_places view)

struct CoachPlace: Codable, Identifiable, Hashable {
    let coachId: UUID
    let courtId: UUID
    let name: String
    let uses: Int
    var id: UUID { courtId }

    enum CodingKeys: String, CodingKey {
        case name, uses
        case coachId = "coach_id"
        case courtId = "court_id"
    }
}

// MARK: - Published review (coach_reviews_public view)

struct PublicReview: Codable, Identifiable, Hashable {
    let id: UUID
    let coachId: UUID
    let serviceType: ListingType
    let serviceId: UUID?
    let serviceName: String?
    let rating: Int
    let publicTags: [String]
    let writtenReview: String?
    let publishedAt: Date?
    /// Month precision only — the exact session time is never public.
    let sessionMonth: String?
    let reviewerName: String
    let reviewerAvatar: String?
    let responseId: UUID?
    let responseBody: String?
    let responsePublishedAt: Date?

    /// "August 2026" from the month-truncated session date.
    var monthLabel: String? {
        guard let sessionMonth else { return nil }
        let parser = DateFormatter()
        parser.dateFormat = "yyyy-MM-dd"
        parser.locale = Locale(identifier: "en_US_POSIX")
        guard let date = parser.date(from: sessionMonth) else { return nil }
        return date.formatted(.dateTime.month(.wide).year())
    }

    var serviceLabel: String {
        if let serviceName { return serviceName }
        switch serviceType {
        case .lesson: return "Private lesson"
        case .paidHit: return "Paid hitting"
        case .freeHit: return "Session"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, rating
        case coachId = "coach_id"
        case serviceType = "service_type"
        case serviceId = "service_id"
        case serviceName = "service_name"
        case publicTags = "public_tags"
        case writtenReview = "written_review"
        case publishedAt = "published_at"
        case sessionMonth = "session_month"
        case reviewerName = "reviewer_name"
        case reviewerAvatar = "reviewer_avatar"
        case responseId = "response_id"
        case responseBody = "response_body"
        case responsePublishedAt = "response_published_at"
    }
}

// MARK: - Eligibility (review_eligibility RPC)

struct ReviewEligibility: Codable, Hashable {
    let eligible: Bool
    let reason: String?
    let revieweeId: UUID?
    let revieweeName: String?
    let serviceType: ListingType?
    let endsAt: Date?
    let windowClosesAt: Date?
    let existingReviewId: UUID?

    enum CodingKeys: String, CodingKey {
        case eligible, reason
        case revieweeId = "reviewee_id"
        case revieweeName = "reviewee_name"
        case serviceType = "service_type"
        case endsAt = "ends_at"
        case windowClosesAt = "window_closes_at"
        case existingReviewId = "existing_review_id"
    }
}

// MARK: - Review prompts (my_review_prompts view)

struct ReviewPrompt: Codable, Identifiable, Hashable {
    let sessionId: UUID
    let serviceType: ListingType
    let endedAt: Date
    let windowClosesAt: Date
    let coachId: UUID
    let coachName: String
    let outcomeRecorded: Bool
    let outcome: OutcomeKind?
    let reviewSubmitted: Bool
    let reviewStatus: ReviewStatus?

    var id: UUID { sessionId }
    var windowOpen: Bool { windowClosesAt > .now }
    /// Show the CTA only while something can still happen.
    var needsAttention: Bool { !reviewSubmitted && outcome == nil && windowOpen }

    enum CodingKeys: String, CodingKey {
        case outcome
        case sessionId = "session_id"
        case serviceType = "service_type"
        case endedAt = "ended_at"
        case windowClosesAt = "window_closes_at"
        case coachId = "coach_id"
        case coachName = "coach_name"
        case outcomeRecorded = "outcome_recorded"
        case reviewSubmitted = "review_submitted"
        case reviewStatus = "review_status"
    }
}

// MARK: - Own review row (reviews table, reviewer-scoped)

struct MyReview: Codable, Identifiable, Hashable {
    let id: UUID
    let sessionId: UUID
    let rating: Int
    let status: ReviewStatus
    let submittedAt: Date?
    let publishedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, rating, status
        case sessionId = "session_id"
        case submittedAt = "submitted_at"
        case publishedAt = "published_at"
    }
}

// MARK: - Availability

/// One bookable window on the coach page. Derived from the coach's
/// active listings — availability IS a listing in this product.
struct CoachAvailabilityWindow: Identifiable, Hashable {
    let listing: MapListing
    var id: UUID { listing.id }

    var dayLabel: String {
        let cal = Calendar.current
        if cal.isDateInToday(listing.windowStart) { return "Today" }
        if cal.isDateInTomorrow(listing.windowStart) { return "Tomorrow" }
        return listing.windowStart.formatted(.dateTime.weekday(.wide))
    }
    var timeLabel: String {
        let start = listing.windowStart.formatted(date: .omitted, time: .shortened)
        let end = listing.windowEnd.formatted(date: .omitted, time: .shortened)
        return "\(start)–\(end)"
    }
    var placeLabel: String { listing.courtName ?? "Nearby area" }
}
