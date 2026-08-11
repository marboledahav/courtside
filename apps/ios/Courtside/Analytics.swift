import Foundation
import os

// ============================================================
// Analytics hooks. Names only plus coarse, non-identifying
// properties — never review text, private notes, exact session
// locations, or message content. The sink is a debug logger
// until a real pipeline exists; call sites are the contract.
// ============================================================

enum Analytics {
    static let coachProfileViewed = "coach_profile_viewed"
    static let coachServiceSelected = "coach_service_selected"
    static let coachAvailabilitySelected = "coach_availability_selected"
    static let coachBookingStarted = "coach_booking_started"
    static let reviewsOpened = "reviews_opened"
    static let reviewPromptViewed = "review_prompt_viewed"
    static let sessionOutcomeSelected = "session_outcome_selected"
    static let reviewRatingSelected = "review_rating_selected"
    static let reviewSubmitted = "review_submitted"
    static let reviewSubmissionFailed = "review_submission_failed"
    static let reviewBookAgainTapped = "review_book_again_tapped"
    static let coachResponseSubmitted = "coach_response_submitted"
    static let reviewReported = "review_reported"

    private static let logger = Logger(subsystem: "life.arb.courtside", category: "analytics")

    /// Properties must be coarse enums/counts (e.g. rating, outcome
    /// kind, service type) — never free text.
    static func track(_ event: String, _ props: [String: String] = [:]) {
        #if DEBUG
        let suffix = props.isEmpty ? "" :
            " " + props.map { "\($0)=\($1)" }.sorted().joined(separator: " ")
        logger.debug("track \(event, privacy: .public)\(suffix, privacy: .public)")
        #endif
    }
}
