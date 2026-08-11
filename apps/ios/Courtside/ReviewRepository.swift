import Foundation
import SwiftUI
import Supabase

// ============================================================
// Repository seam for the review + coach-profile feature.
// Views talk to these protocols through the environment — never
// to Supabase directly — so fixtures, previews, and a future
// backend swap are all injection points, not rewrites.
// ============================================================

protocol CoachRepository: Sendable {
    func coachProfile(_ coachId: UUID) async throws -> CoachProfile?
    func services(_ coachId: UUID) async throws -> [CoachService]
    func availability(_ coachId: UUID) async throws -> [CoachAvailabilityWindow]
    func places(_ coachId: UUID) async throws -> [CoachPlace]
    func hasCompletedSession(with coachId: UUID) async throws -> Bool
    func isBlocked(_ coachId: UUID) async throws -> Bool
    func block(_ coachId: UUID) async throws
    func reportProfile(_ coachId: UUID, reason: String, note: String?) async throws
    func upsertService(_ draft: ServiceDraft) async throws
}

protocol ReviewRepository: Sendable {
    func eligibility(sessionId: UUID) async throws -> ReviewEligibility
    func prompts() async throws -> [ReviewPrompt]
    func coachReviews(coachId: UUID, serviceType: ListingType?, sort: ReviewSort,
                      offset: Int, limit: Int) async throws -> [PublicReview]
    func submitOutcome(sessionId: UUID, outcome: OutcomeKind,
                       structuredReason: String?, privateNote: String?) async throws
    func submitReview(sessionId: UUID, rating: Int, publicTags: [String],
                      privateTags: [String], written: String?,
                      wouldBookAgain: WouldBookAgain) async throws -> MyReview
    func myReview(sessionId: UUID) async throws -> MyReview?
    func reportNoShow(sessionId: UUID) async throws
    func submitCoachResponse(reviewId: UUID, body: String) async throws
    func updateCoachResponse(responseId: UUID, body: String) async throws
    func deleteCoachResponse(responseId: UUID) async throws
    func reportReview(reviewId: UUID, reason: String, note: String?) async throws
}

// MARK: - Error presentation

/// Review-domain error codes -> sentences; falls back to the app-wide map.
func friendlyReviewError(_ error: Error) -> String {
    let raw = (error as? PostgrestError)?.message ?? error.localizedDescription
    let map: [String: String] = [
        "not_participant": "Only people who were part of this session can do that.",
        "not_provider_session": "Free hits don't take coach reviews.",
        "reviewer_is_provider": "Clients review coaches — not the other way around.",
        "session_cancelled": "This session was cancelled, so it can't be reviewed.",
        "session_no_show": "This session was reported as a no-show.",
        "session_not_ended": "You can review once the session has ended.",
        "marked_not_happened": "You marked this session as not having happened.",
        "already_reviewed": "You've already reviewed this session.",
        "blocked": "Reviews aren't available between blocked accounts.",
        "review_window_closed": "The review period for this session has ended.",
        "rating_required": "Pick a star rating to continue.",
        "review_too_long": "Reviews are limited to 500 characters.",
        "already_responded": "You've already responded to this review.",
        "review_not_published": "This review isn't published.",
        "response_too_long": "Responses are limited to 500 characters.",
        "edit_window_closed": "Responses can only be edited for 24 hours.",
        "already_reported": "You've already reported this review.",
    ]
    return map[raw] ?? friendlyError(error)
}

// MARK: - Supabase implementations

struct SupabaseCoachRepository: CoachRepository {
    func coachProfile(_ coachId: UUID) async throws -> CoachProfile? {
        let rows: [CoachProfile] = try await supa.from("coach_profiles").select()
            .eq("id", value: coachId).limit(1).execute().value
        return rows.first
    }

    func services(_ coachId: UUID) async throws -> [CoachService] {
        try await supa.from("services").select()
            .eq("owner_id", value: coachId).eq("active", value: true)
            .order("sort_order").execute().value
    }

    func availability(_ coachId: UUID) async throws -> [CoachAvailabilityWindow] {
        let listings: [MapListing] = try await supa.from("listings_map").select()
            .eq("owner_id", value: coachId)
            .in("type", values: [ListingType.paidHit.rawValue, ListingType.lesson.rawValue])
            .order("window_start").limit(3).execute().value
        return listings.map(CoachAvailabilityWindow.init)
    }

    func places(_ coachId: UUID) async throws -> [CoachPlace] {
        try await supa.from("coach_places").select()
            .eq("coach_id", value: coachId).execute().value
    }

    func hasCompletedSession(with coachId: UUID) async throws -> Bool {
        struct Row: Codable { let completed_sessions: Int }
        let rows: [Row] = try await supa.from("connections").select("completed_sessions")
            .eq("other_id", value: coachId).limit(1).execute().value
        return (rows.first?.completed_sessions ?? 0) > 0
    }

    func isBlocked(_ coachId: UUID) async throws -> Bool {
        struct P: Encodable { let p_a: UUID; let p_b: UUID }
        let me = try await supa.auth.session.user.id
        return try await supa.rpc("is_user_blocked", params: P(p_a: me, p_b: coachId))
            .execute().value
    }

    func block(_ coachId: UUID) async throws {
        struct P: Encodable { let p_profile_id: UUID }
        try await supa.rpc("block_user", params: P(p_profile_id: coachId)).execute()
    }

    func reportProfile(_ coachId: UUID, reason: String, note: String?) async throws {
        struct P: Encodable { let p_profile_id: UUID; let p_reason: String; let p_note: String? }
        try await supa.rpc("report_profile", params: P(
            p_profile_id: coachId, p_reason: reason, p_note: note)).execute()
    }

    func upsertService(_ draft: ServiceDraft) async throws {
        struct P: Encodable {
            let p_id: UUID?
            let p_listing_type: String
            let p_name: String
            let p_summary: String?
            let p_details: String?
            let p_duration_min: Int
            let p_duration_max_min: Int?
            let p_price_cents: Int?
            let p_price_is_starting: Bool
            let p_levels_label: String?
            let p_court_fee_policy: String?
            let p_active: Bool
            let p_sort_order: Int
        }
        try await supa.rpc("upsert_service", params: P(
            p_id: draft.id,
            p_listing_type: draft.listingType.rawValue,
            p_name: draft.name,
            p_summary: draft.summary.isEmpty ? nil : draft.summary,
            p_details: draft.details.isEmpty ? nil : draft.details,
            p_duration_min: draft.durationMin,
            p_duration_max_min: draft.durationMaxMin,
            p_price_cents: draft.priceCents,
            p_price_is_starting: draft.priceIsStarting,
            p_levels_label: draft.levelsLabel.isEmpty ? nil : draft.levelsLabel,
            p_court_fee_policy: draft.courtFeePolicy.isEmpty ? nil : draft.courtFeePolicy,
            p_active: draft.active,
            p_sort_order: draft.sortOrder
        )).execute()
    }
}

struct SupabaseReviewRepository: ReviewRepository {
    private let myReviewColumns = "id,session_id,rating,status,submitted_at,published_at"

    func eligibility(sessionId: UUID) async throws -> ReviewEligibility {
        struct P: Encodable { let p_session_id: UUID }
        let rows: [ReviewEligibility] = try await supa
            .rpc("review_eligibility", params: P(p_session_id: sessionId)).execute().value
        return rows.first
            ?? ReviewEligibility(eligible: false, reason: "not_participant", revieweeId: nil,
                                 revieweeName: nil, serviceType: nil, endsAt: nil,
                                 windowClosesAt: nil, existingReviewId: nil)
    }

    func prompts() async throws -> [ReviewPrompt] {
        try await supa.from("my_review_prompts").select()
            .order("ended_at", ascending: false).execute().value
    }

    func coachReviews(coachId: UUID, serviceType: ListingType?, sort: ReviewSort,
                      offset: Int, limit: Int) async throws -> [PublicReview] {
        var query = supa.from("coach_reviews_public").select()
            .eq("coach_id", value: coachId)
        if let serviceType {
            query = query.eq("service_type", value: serviceType.rawValue)
        }
        let ordered = switch sort {
        case .mostRecent:
            query.order("published_at", ascending: false)
        case .highestRated:
            query.order("rating", ascending: false).order("published_at", ascending: false)
        case .lowestRated:
            query.order("rating", ascending: true).order("published_at", ascending: false)
        }
        return try await ordered.range(from: offset, to: offset + limit - 1).execute().value
    }

    func submitOutcome(sessionId: UUID, outcome: OutcomeKind,
                       structuredReason: String?, privateNote: String?) async throws {
        struct P: Encodable {
            let p_session_id: UUID
            let p_outcome: String
            let p_structured_reason: String?
            let p_private_note: String?
        }
        try await supa.rpc("submit_session_outcome", params: P(
            p_session_id: sessionId, p_outcome: outcome.rawValue,
            p_structured_reason: structuredReason, p_private_note: privateNote
        )).execute()
    }

    func submitReview(sessionId: UUID, rating: Int, publicTags: [String],
                      privateTags: [String], written: String?,
                      wouldBookAgain: WouldBookAgain) async throws -> MyReview {
        struct P: Encodable {
            let p_session_id: UUID
            let p_rating: Int
            let p_public_tags: [String]
            let p_private_tags: [String]
            let p_written_review: String?
            let p_would_book_again: String
        }
        let reviewId: UUID = try await supa.rpc("submit_review", params: P(
            p_session_id: sessionId, p_rating: rating,
            p_public_tags: publicTags, p_private_tags: privateTags,
            p_written_review: written, p_would_book_again: wouldBookAgain.rawValue
        )).execute().value
        return try await supa.from("reviews").select(myReviewColumns)
            .eq("id", value: reviewId).single().execute().value
    }

    func myReview(sessionId: UUID) async throws -> MyReview? {
        let rows: [MyReview] = try await supa.from("reviews").select(myReviewColumns)
            .eq("session_id", value: sessionId).limit(1).execute().value
        return rows.first
    }

    func reportNoShow(sessionId: UUID) async throws {
        struct P: Encodable { let p_session_id: UUID }
        try await supa.rpc("report_no_show", params: P(p_session_id: sessionId)).execute()
    }

    func submitCoachResponse(reviewId: UUID, body: String) async throws {
        struct P: Encodable { let p_review_id: UUID; let p_body: String }
        try await supa.rpc("respond_to_review", params: P(p_review_id: reviewId, p_body: body))
            .execute()
    }

    func updateCoachResponse(responseId: UUID, body: String) async throws {
        struct P: Encodable { let p_response_id: UUID; let p_body: String }
        try await supa.rpc("update_review_response",
                           params: P(p_response_id: responseId, p_body: body)).execute()
    }

    func deleteCoachResponse(responseId: UUID) async throws {
        struct P: Encodable { let p_response_id: UUID }
        try await supa.rpc("delete_review_response", params: P(p_response_id: responseId))
            .execute()
    }

    func reportReview(reviewId: UUID, reason: String, note: String?) async throws {
        struct P: Encodable { let p_review_id: UUID; let p_reason: String; let p_note: String? }
        try await supa.rpc("report_review", params: P(
            p_review_id: reviewId, p_reason: reason, p_note: note)).execute()
    }
}

// MARK: - Injection

/// Chosen once at launch. `REVIEW_FIXTURES=1` (DEBUG) points every
/// review surface at the in-memory fixture world instead of Supabase.
enum ReviewBackend {
    static let usesFixtures: Bool = {
        #if DEBUG
        ProcessInfo.processInfo.environment["REVIEW_FIXTURES"] == "1"
        #else
        false
        #endif
    }()

    static let review: any ReviewRepository = {
        #if DEBUG
        if usesFixtures { return FixtureReviewRepository(world: .shared) }
        #endif
        return SupabaseReviewRepository()
    }()

    static let coach: any CoachRepository = {
        #if DEBUG
        if usesFixtures { return FixtureCoachRepository(world: .shared) }
        #endif
        return SupabaseCoachRepository()
    }()
}

private struct ReviewRepositoryKey: EnvironmentKey {
    static let defaultValue: any ReviewRepository = ReviewBackend.review
}
private struct CoachRepositoryKey: EnvironmentKey {
    static let defaultValue: any CoachRepository = ReviewBackend.coach
}

extension EnvironmentValues {
    var reviewRepository: any ReviewRepository {
        get { self[ReviewRepositoryKey.self] }
        set { self[ReviewRepositoryKey.self] = newValue }
    }
    var coachRepository: any CoachRepository {
        get { self[CoachRepositoryKey.self] }
        set { self[CoachRepositoryKey.self] = newValue }
    }
}
