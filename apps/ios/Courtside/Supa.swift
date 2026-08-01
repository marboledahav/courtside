import Foundation
import Supabase

// ============================================================
// Single Supabase client + typed API surface.
// Reads: views (listings_map, courts_view, my_hits, my_requests,
// connections). Writes: RPCs only — mirrors the database contract.
// ============================================================

let supa = SupabaseClient(
    supabaseURL: Config.supabaseURL,
    supabaseKey: Config.supabaseAnonKey
)

private let isoFormatter: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f
}()

extension Date {
    var pgString: String { isoFormatter.string(from: self) }
}

enum Api {

    // MARK: Reads

    static func courts() async throws -> [Court] {
        try await supa.from("courts_view").select().order("name").execute().value
    }

    static func mapListings() async throws -> [MapListing] {
        try await supa.from("listings_map").select().order("window_start").execute().value
    }

    static func listingsAt(courtId: UUID) async throws -> [MapListing] {
        try await supa.from("listings_map").select()
            .eq("court_id", value: courtId).order("window_start").execute().value
    }

    static func courtOptions(listingId: UUID) async throws -> [UUID] {
        struct Row: Codable { let court_id: UUID }
        let rows: [Row] = try await supa.from("listing_courts").select("court_id")
            .eq("listing_id", value: listingId).execute().value
        return rows.map(\.court_id)
    }

    static func myHits() async throws -> [MyHit] {
        try await supa.from("my_hits").select().order("start_at").execute().value
    }

    static func myRequests() async throws -> [MyRequest] {
        try await supa.from("my_requests").select()
            .eq("status", value: "pending").order("created_at").execute().value
    }

    static func connections() async throws -> [Connection] {
        try await supa.from("connections").select()
            .order("last_session_at", ascending: false).execute().value
    }

    static func myProfile() async throws -> Profile {
        let uid = try await supa.auth.session.user.id
        return try await supa.from("profiles").select()
            .eq("id", value: uid).single().execute().value
    }

    static func updateProfile(_ p: Profile) async throws {
        try await supa.from("profiles").update(p).eq("id", value: p.id).execute()
    }

    // MARK: Writes (RPCs)

    struct CreateListingParams: Encodable {
        var p_type: String
        var p_window_start: String
        var p_window_end: String
        var p_duration_min: Int
        var p_location_mode: String
        var p_court_id: UUID?
        var p_court_ids: [UUID]?
        var p_area_lng: Double?
        var p_area_lat: Double?
        var p_area_radius_m: Int?
        var p_level_min: Double?
        var p_level_max: Double?
        var p_price_cents: Int?
        var p_description: String?
        var p_publish: Bool
    }

    @discardableResult
    static func createListing(_ params: CreateListingParams) async throws -> UUID {
        try await supa.rpc("create_listing", params: params).execute().value
    }

    struct CreateRequestParams: Encodable {
        var p_listing_id: UUID
        var p_proposed_start: String
        var p_court_id: UUID?
        var p_message: String?
    }

    @discardableResult
    static func createRequest(_ params: CreateRequestParams) async throws -> UUID {
        try await supa.rpc("create_request", params: params).execute().value
    }

    @discardableResult
    static func acceptRequest(_ id: UUID) async throws -> UUID {
        struct P: Encodable { let p_request_id: UUID }
        return try await supa.rpc("accept_request", params: P(p_request_id: id)).execute().value
    }

    static func declineRequest(_ id: UUID) async throws {
        struct P: Encodable { let p_request_id: UUID }
        try await supa.rpc("decline_request", params: P(p_request_id: id)).execute()
    }

    static func withdrawRequest(_ id: UUID) async throws {
        struct P: Encodable { let p_request_id: UUID }
        try await supa.rpc("withdraw_request", params: P(p_request_id: id)).execute()
    }

    static func counterRequest(_ id: UUID, start: Date, courtId: UUID?) async throws {
        struct P: Encodable {
            let p_request_id: UUID
            let p_proposed_start: String
            let p_court_id: UUID?
        }
        try await supa.rpc("counter_request",
            params: P(p_request_id: id, p_proposed_start: start.pgString, p_court_id: courtId)
        ).execute()
    }

    static func cancelSession(_ id: UUID) async throws {
        struct P: Encodable { let p_session_id: UUID }
        try await supa.rpc("cancel_session", params: P(p_session_id: id)).execute()
    }

    static func completeSession(_ id: UUID) async throws {
        struct P: Encodable { let p_session_id: UUID }
        try await supa.rpc("complete_session", params: P(p_session_id: id)).execute()
    }

    static func closeListing(_ id: UUID) async throws {
        struct P: Encodable { let p_listing_id: UUID }
        try await supa.rpc("close_listing", params: P(p_listing_id: id)).execute()
    }
}

// MARK: - Error presentation

/// Database error codes -> human sentences. Anything unknown passes through.
func friendlyError(_ error: Error) -> String {
    let raw = (error as? PostgrestError)?.message ?? error.localizedDescription
    let map: [String: String] = [
        "cannot_request_own_listing": "That's your own listing.",
        "request_already_pending": "You already have a pending request for this listing.",
        "schedule_conflict": "That time overlaps a session already on your schedule.",
        "listing_not_active": "This listing is no longer available.",
        "proposed_time_outside_window": "Pick a time inside the availability window.",
        "court_outside_area": "That court is outside this player's travel area.",
        "court_required": "Pick a court for this session.",
        "not_authorized": "Waiting on the other player to respond.",
        "request_not_pending": "This request was already resolved.",
        "window_in_past": "The availability window has already passed.",
        "need_at_least_two_courts": "Pick at least two court options.",
        "price_required": "Set a price for paid sessions.",
    ]
    return map[raw] ?? raw
}
