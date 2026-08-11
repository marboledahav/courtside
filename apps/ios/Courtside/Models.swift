import Foundation
import CoreLocation

// ============================================================
// Mirrors supabase/migrations — keep in ONE file so drift is obvious.
// Explicit CodingKeys map snake_case columns; extra JSON keys
// (e.g. raw geography columns) are simply not decoded.
// ============================================================

// MARK: - Enums

enum ListingType: String, Codable, CaseIterable, Identifiable {
    case freeHit = "free_hit"
    case paidHit = "paid_hit"
    case lesson

    var id: String { rawValue }
    var label: String {
        switch self {
        case .freeHit: "Free Hit"
        case .paidHit: "Paid Hit"
        case .lesson: "Lesson"
        }
    }
    var icon: String {
        switch self {
        case .freeHit: "tennisball.fill"
        case .paidHit: "dollarsign.circle.fill"
        case .lesson: "graduationcap.fill"
        }
    }
}

enum LocationMode: String, Codable, CaseIterable, Identifiable {
    case fixedCourt = "fixed_court"
    case courtOptions = "court_options"
    case flexibleArea = "flexible_area"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .fixedCourt: "Fixed court"
        case .courtOptions: "Court options"
        case .flexibleArea: "Flexible area"
        }
    }
}

enum RequestStatus: String, Codable {
    case pending, accepted, declined, withdrawn, expired
}

enum SessionStatus: String, Codable {
    case confirmed, completed, cancelled
    case noShow = "no_show"
}

// MARK: - Rows

struct Profile: Codable, Identifiable, Equatable {
    let id: UUID
    var displayName: String
    var avatarUrl: String?
    var ntrp: Double?
    var bio: String?
    var homeAreaLabel: String?
    var travelRadiusM: Int
    var lookingForFreeHits: Bool
    var offersFreeHits: Bool
    var offersPaidHits: Bool
    var offersLessons: Bool
    var paidHitRateCents: Int?
    var lessonRateCents: Int?
    // Onboarding: playing area is a ZIP centroid, never a device location.
    var postalCode: String?
    var areaCenterLat: Double?
    var areaCenterLng: Double?
    var ratingSystem: String?      // "usta" | "utr"
    var ratingValue: Double?
    var ratingUnknown: Bool
    var notifyMatches: Bool
    var onboardingComplete: Bool

    var areaCenter: CLLocationCoordinate2D? {
        guard let areaCenterLat, let areaCenterLng else { return nil }
        return .init(latitude: areaCenterLat, longitude: areaCenterLng)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
        case ntrp, bio
        case homeAreaLabel = "home_area_label"
        case travelRadiusM = "travel_radius_m"
        case lookingForFreeHits = "looking_for_free_hits"
        case offersFreeHits = "offers_free_hits"
        case offersPaidHits = "offers_paid_hits"
        case offersLessons = "offers_lessons"
        case paidHitRateCents = "paid_hit_rate_cents"
        case lessonRateCents = "lesson_rate_cents"
        case postalCode = "postal_code"
        case areaCenterLat = "area_center_lat"
        case areaCenterLng = "area_center_lng"
        case ratingSystem = "rating_system"
        case ratingValue = "rating_value"
        case ratingUnknown = "rating_unknown"
        case notifyMatches = "notify_matches"
        case onboardingComplete = "onboarding_complete"
    }
}

struct Court: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let address: String?
    let access: String?
    let indoor: Bool?
    let surface: String?
    let courtCount: Int?
    let lights: Bool?
    let notes: String?
    let lat: Double
    let lng: Double
    let activeListingCount: Int

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) }

    enum CodingKeys: String, CodingKey {
        case id, name, address, access, indoor, surface, notes, lat, lng
        case courtCount = "court_count"
        case lights
        case activeListingCount = "active_listing_count"
    }
}

struct MapListing: Codable, Identifiable, Hashable {
    let id: UUID
    let ownerId: UUID
    let ownerName: String
    let ownerNtrp: Double?
    let type: ListingType
    let windowStart: Date
    let windowEnd: Date
    let durationMin: Int
    let locationMode: LocationMode
    let courtId: UUID?
    let courtName: String?
    let areaRadiusM: Int?
    let levelMin: Double?
    let levelMax: Double?
    let priceCents: Int?
    let description: String?
    let displayLat: Double?
    let displayLng: Double?

    var coordinate: CLLocationCoordinate2D? {
        guard let displayLat, let displayLng else { return nil }
        return .init(latitude: displayLat, longitude: displayLng)
    }

    enum CodingKeys: String, CodingKey {
        case id, type, description
        case ownerId = "owner_id"
        case ownerName = "owner_name"
        case ownerNtrp = "owner_ntrp"
        case windowStart = "window_start"
        case windowEnd = "window_end"
        case durationMin = "duration_min"
        case locationMode = "location_mode"
        case courtId = "court_id"
        case courtName = "court_name"
        case areaRadiusM = "area_radius_m"
        case levelMin = "level_min"
        case levelMax = "level_max"
        case priceCents = "price_cents"
        case displayLat = "display_lat"
        case displayLng = "display_lng"
    }
}

struct MyHit: Codable, Identifiable, Hashable {
    let id: UUID
    let listingId: UUID
    let type: ListingType
    let status: SessionStatus
    let startAt: Date
    let durationMin: Int
    let priceCents: Int?
    let courtId: UUID
    let courtName: String
    let myRole: String
    let otherId: UUID
    let otherName: String

    var endAt: Date { startAt.addingTimeInterval(Double(durationMin) * 60) }

    enum CodingKeys: String, CodingKey {
        case id, type, status
        case listingId = "listing_id"
        case startAt = "start_at"
        case durationMin = "duration_min"
        case priceCents = "price_cents"
        case courtId = "court_id"
        case courtName = "court_name"
        case myRole = "my_role"
        case otherId = "other_id"
        case otherName = "other_name"
    }
}

struct MyRequest: Codable, Identifiable, Hashable {
    let id: UUID
    let listingId: UUID
    let status: RequestStatus
    let proposedStart: Date
    let message: String?
    let lastOfferBy: String
    let createdAt: Date
    let listingType: ListingType
    let durationMin: Int
    let priceCents: Int?
    let windowStart: Date
    let windowEnd: Date
    let direction: String  // 'incoming' | 'outgoing'
    let otherId: UUID
    let otherName: String
    let otherNtrp: Double?
    let proposedCourtId: UUID?
    let proposedCourtName: String?

    var isIncoming: Bool { direction == "incoming" }
    /// The party who did NOT make the last offer may accept.
    var isMyTurn: Bool {
        (isIncoming && lastOfferBy == "requester") || (!isIncoming && lastOfferBy == "owner")
    }

    enum CodingKeys: String, CodingKey {
        case id, status, message, direction
        case listingId = "listing_id"
        case proposedStart = "proposed_start"
        case lastOfferBy = "last_offer_by"
        case createdAt = "created_at"
        case listingType = "listing_type"
        case durationMin = "duration_min"
        case priceCents = "price_cents"
        case windowStart = "window_start"
        case windowEnd = "window_end"
        case otherId = "other_id"
        case otherName = "other_name"
        case otherNtrp = "other_ntrp"
        case proposedCourtId = "proposed_court_id"
        case proposedCourtName = "proposed_court_name"
    }
}

struct Connection: Codable, Identifiable, Hashable {
    let otherId: UUID
    let displayName: String
    let avatarUrl: String?
    let ntrp: Double?
    let sessionTypes: [ListingType]
    let lastSessionAt: Date
    let completedSessions: Int

    var id: UUID { otherId }

    enum CodingKeys: String, CodingKey {
        case otherId = "other_id"
        case displayName = "display_name"
        case avatarUrl = "avatar_url"
        case ntrp
        case sessionTypes = "session_types"
        case lastSessionAt = "last_session_at"
        case completedSessions = "completed_sessions"
    }
}

// MARK: - Formatting helpers

extension Int {
    /// 4000 -> "$40"
    var asPrice: String {
        let d = Double(self) / 100
        return d.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "$%.0f", d) : String(format: "$%.2f", d)
    }
}

extension Double {
    /// 4.5 -> "4.5"
    var asNtrp: String { String(format: "%.1f", self) }
}
