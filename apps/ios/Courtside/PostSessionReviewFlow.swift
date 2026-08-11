import SwiftUI
import Observation

// ============================================================
// Post-session loop, one near-full-height sheet:
//
//   How did it go?  ->  what happened decides the road
//     completed            -> rating -> text -> done
//     completed w/ changes -> short reason -> same review road
//     didn't happen        -> resolution (never a public review)
//     need help            -> support routing
//
// The outcome is recorded before any star is shown; a review is
// only offered when the session actually took place. The whole
// draft survives a failed submission — nothing the user typed
// is ever thrown away.
// ============================================================

// MARK: - Draft (preserved across failures, persisted per session)

struct ReviewDraft: Codable {
    var rating = 0
    var text = ""
    var wouldBookAgain: WouldBookAgain?

    var isEmpty: Bool { rating == 0 && text.isEmpty && wouldBookAgain == nil }

    static func storageKey(_ sessionId: UUID) -> String {
        "reviewDraft-\(sessionId.uuidString)"
    }

    static func restore(_ sessionId: UUID) -> ReviewDraft? {
        guard let data = UserDefaults.standard.data(forKey: storageKey(sessionId)) else { return nil }
        return try? JSONDecoder().decode(ReviewDraft.self, from: data)
    }

    func persist(_ sessionId: UUID) {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey(sessionId))
        }
    }

    static func clear(_ sessionId: UUID) {
        UserDefaults.standard.removeObject(forKey: storageKey(sessionId))
    }
}

// MARK: - Store

@Observable
final class ReviewFlowStore {
    let sessionId: UUID
    private let repo: any ReviewRepository

    var eligibility: ReviewEligibility?
    var eligibilityLoaded = false
    var draft = ReviewDraft()
    var changeReason: String?
    var submitting = false
    var submitError: String?
    var submitted: MyReview?

    init(sessionId: UUID, repo: any ReviewRepository) {
        self.sessionId = sessionId
        self.repo = repo
        if let saved = ReviewDraft.restore(sessionId) {
            draft = saved
        }
    }

    var coachFirstName: String {
        eligibility?.revieweeName.map { String($0.split(separator: " ").first ?? "") } ?? "your coach"
    }

    @MainActor
    func loadEligibility() async {
        guard !eligibilityLoaded else { return }
        eligibility = try? await repo.eligibility(sessionId: sessionId)
        eligibilityLoaded = true
    }

    /// Outcomes are operational truth — record them as soon as the
    /// user answers, independent of whether a review follows. A
    /// confirmed session that completed also gets marked completed,
    /// so Connections and the Passport stay honest.
    @MainActor
    func recordOutcome(_ outcome: OutcomeKind, reason: String? = nil, note: String? = nil) {
        Analytics.track(Analytics.sessionOutcomeSelected, ["outcome": outcome.rawValue])
        let sessionId = sessionId
        Task {
            try? await repo.submitOutcome(sessionId: sessionId, outcome: outcome,
                                          structuredReason: reason, privateNote: note)
            if outcome == .completedAsPlanned || outcome == .completedWithChanges {
                try? await Api.completeSession(sessionId)
            }
        }
    }

    @MainActor
    func reportNoShow() async -> Bool {
        do {
            try await repo.reportNoShow(sessionId: sessionId)
            return true
        } catch {
            submitError = friendlyReviewError(error)
            return false
        }
    }

    @MainActor
    func submitReview() async {
        guard draft.rating >= 1, let bookAgain = draft.wouldBookAgain else { return }
        submitting = true
        submitError = nil
        draft.persist(sessionId)
        defer { submitting = false }
        do {
            let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let review = try await repo.submitReview(
                sessionId: sessionId,
                rating: draft.rating,
                publicTags: [],
                privateTags: [],
                written: text.isEmpty ? nil : text,
                wouldBookAgain: bookAgain)
            Analytics.track(Analytics.reviewSubmitted, [
                "rating": "\(draft.rating)",
                "has_text": text.isEmpty ? "0" : "1",
            ])
            ReviewDraft.clear(sessionId)
            submitted = review
        } catch {
            Analytics.track(Analytics.reviewSubmissionFailed)
            submitError = friendlyReviewError(error)
        }
    }
}

// MARK: - Flow

private enum ReviewStage: Hashable {
    case changes, resolution, help, rating, text, success
}

struct PostSessionReviewFlow: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.reviewRepository) private var repo
    @Environment(AppState.self) private var app

    let sessionId: UUID
    /// Book-again routing, wired by the presenting surface with the
    /// previous session's context. Optional; the button hides without it.
    var onBookAgain: (() -> Void)? = nil

    @State private var store: ReviewFlowStore?
    @State private var path: [ReviewStage] = []
    @State private var appeared = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let store, store.eligibilityLoaded {
                    OutcomeStepView(store: store, path: $path) { dismiss() }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationDestination(for: ReviewStage.self) { stage in
                if let store {
                    switch stage {
                    case .changes: ChangesStepView(store: store, path: $path)
                    case .resolution: ResolutionStepView(store: store) { dismiss() }
                    case .help: HelpStepView(store: store) { dismiss() }
                    case .rating: RatingStepView(store: store, path: $path)
                    case .text: TextStepView(store: store, path: $path) { dismiss() }
                    case .success:
                        ReviewSuccessView(store: store, onBookAgain: onBookAgain) { dismiss() }
                    }
                }
            }
        }
        .tint(Theme.accent)
        .interactiveDismissDisabled(store?.submitting == true)
        .sensoryFeedback(.impact(weight: .light), trigger: appeared)
        .task {
            if store == nil { store = ReviewFlowStore(sessionId: sessionId, repo: repo) }
            await store?.loadEligibility()
            Analytics.track(Analytics.reviewPromptViewed)
            appeared = true
        }
    }
}

// MARK: - Shared step scaffolding

private struct StepScaffold<Content: View, Footer: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                        .fixedSize(horizontal: false, vertical: true)
                }
                content
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Color(.systemBackground))
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) { footer }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 6)
                .background(Color(.systemBackground))
        }
    }
}

private struct PrimaryStepButton: View {
    let title: String
    var disabled = false
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if busy {
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text("Submitting review…")
                    }
                } else {
                    Text(title)
                }
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(disabled ? Color(.systemGray3) : Theme.forest, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled || busy)
        .animation(.easeInOut(duration: 0.15), value: disabled)
    }
}

private struct QuietStepButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(title, action: action)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color(.secondaryLabel))
            .frame(height: 40)
    }
}

// MARK: - Step 0: outcome

private struct OutcomeStepView: View {
    @Bindable var store: ReviewFlowStore
    @Binding var path: [ReviewStage]
    let onClose: () -> Void

    var body: some View {
        Group {
            if let e = store.eligibility, !e.eligible, let blocker = ineligibleContent(e) {
                blocker
            } else {
                outcomeOptions
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Not now", action: onClose)
                    .font(.subheadline)
                    .tint(Color(.secondaryLabel))
            }
        }
    }

    private var outcomeOptions: some View {
        StepScaffold(title: "How did the session go?",
                     subtitle: "Tell us what happened before leaving a review.") {
            VStack(spacing: 2) {
                outcomeRow(
                    icon: "checkmark.circle",
                    title: "Completed as planned",
                    subtitle: "The session happened at the agreed time and place."
                ) {
                    store.recordOutcome(.completedAsPlanned)
                    path.append(.rating)
                }
                outcomeRow(
                    icon: "arrow.triangle.2.circlepath",
                    title: "Completed with changes",
                    subtitle: "It happened with a different time, place, or duration."
                ) {
                    path.append(.changes)
                }
                outcomeRow(
                    icon: "xmark.circle",
                    title: "It didn't happen",
                    subtitle: "Someone couldn't make it, or it was called off."
                ) {
                    path.append(.resolution)
                }
                outcomeRow(
                    icon: "lifepreserver",
                    title: "I need help",
                    subtitle: "There was a safety, conduct, or payment problem."
                ) {
                    path.append(.help)
                }
            }
            .padding(.top, 10)
        } footer: {
            QuietStepButton(title: "Not now", action: onClose)
        }
        .navigationBarBackButtonHidden()
    }

    private func outcomeRow(icon: String, title: String, subtitle: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(Color(.label))
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color(.label))
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(.tertiaryLabel))
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Divider().opacity(0.6) }
    }

    /// Sessions that can't reach the review road get an honest state
    /// instead of a star form.
    @ViewBuilder
    private func ineligibleContent(_ e: ReviewEligibility) -> (some View)? {
        switch e.reason {
        case "already_reviewed":
            infoState(icon: "checkmark.seal",
                      title: "Already reviewed",
                      message: "You've reviewed this session — thanks for helping other players.")
        case "review_window_closed":
            infoState(icon: "clock",
                      title: "Review period ended",
                      message: "Reviews stay open for 14 days after a session. This one has closed, but future sessions can still be reviewed.")
        case "session_cancelled":
            infoState(icon: "calendar.badge.minus",
                      title: "Session was cancelled",
                      message: "Cancelled sessions don't take public reviews. If something went wrong, you can report it from the session.")
        case "session_no_show":
            infoState(icon: "person.slash",
                      title: "Reported as a no-show",
                      message: "This session was reported as a no-show, so it can't take a public review. Our team may follow up.")
        case "session_not_ended":
            infoState(icon: "clock",
                      title: "Session hasn't ended",
                      message: "You can share how it went once the session is over.")
        default:
            infoState(icon: "info.circle",
                      title: "Review unavailable",
                      message: friendlyReviewError(NSError(
                        domain: "", code: 0,
                        userInfo: [NSLocalizedDescriptionKey: e.reason ?? "not_participant"])))
        }
    }

    private func infoState(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Color(.secondaryLabel))
            Text(title)
                .font(.title3.weight(.semibold))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color(.secondaryLabel))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
            Button {
                onClose()
            } label: {
                Text("Done")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Theme.forest, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .background(Color(.systemBackground))
    }
}

// MARK: - Completed with changes

private struct ChangesStepView: View {
    @Bindable var store: ReviewFlowStore
    @Binding var path: [ReviewStage]

    private let reasons: [(String, String)] = [
        ("different_time", "Different time"),
        ("different_court", "Different court"),
        ("different_duration", "Different duration"),
        ("other", "Other"),
    ]

    var body: some View {
        StepScaffold(title: "What changed?",
                     subtitle: "Just for our records — it won't appear in your review.") {
            VStack(spacing: 2) {
                ForEach(reasons, id: \.0) { value, label in
                    Button {
                        store.changeReason = value
                    } label: {
                        HStack {
                            Text(label)
                                .font(.body.weight(.medium))
                                .foregroundStyle(Color(.label))
                            Spacer()
                            Image(systemName: store.changeReason == value
                                  ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 20))
                                .foregroundStyle(store.changeReason == value
                                                 ? Theme.accent : Color(.systemGray3))
                        }
                        .padding(.vertical, 13)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .bottom) { Divider().opacity(0.6) }
                }
            }
            .padding(.top, 10)
        } footer: {
            PrimaryStepButton(title: "Continue") {
                store.recordOutcome(.completedWithChanges, reason: store.changeReason)
                path.append(.rating)
            }
        }
    }
}

// MARK: - It didn't happen (resolution, never a public review)

private struct ResolutionStepView: View {
    @Environment(AppState.self) private var app
    @Bindable var store: ReviewFlowStore
    let onClose: () -> Void

    @State private var reason: String?
    @State private var note = ""
    @State private var reportingNoShow = false
    @State private var resolved: String?

    private let reasons: [(String, String)] = [
        ("coach_no_show", "The coach didn't attend"),
        ("i_could_not_attend", "I couldn't attend"),
        ("agreed_cancel", "We agreed to cancel"),
        ("agreed_reschedule", "We agreed to reschedule"),
        ("other", "Other"),
    ]

    var body: some View {
        if let resolved {
            VStack(spacing: 10) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(Theme.accent)
            Text(resolved)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text("Thanks for closing the loop — this never becomes a public review.")
                .font(.subheadline)
                .foregroundStyle(Color(.secondaryLabel))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
            Button {
                onClose()
            } label: {
                Text("Done")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Theme.forest, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            }
            .background(Color(.systemBackground))
            .navigationBarBackButtonHidden()
            .sensoryFeedback(.success, trigger: resolved)
        } else {
            StepScaffold(title: "What happened?",
                         subtitle: "No-shows and cancellations are handled separately from reviews.") {
                VStack(spacing: 2) {
                    ForEach(reasons, id: \.0) { value, label in
                        Button {
                            reason = value
                        } label: {
                            HStack {
                                Text(label)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(Color(.label))
                                Spacer()
                                Image(systemName: reason == value
                                      ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(reason == value
                                                     ? Theme.accent : Color(.systemGray3))
                            }
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .bottom) { Divider().opacity(0.6) }
                    }
                }
                .padding(.top, 10)

                TextField("Add a note (optional)", text: $note, axis: .vertical)
                    .font(.subheadline)
                    .lineLimit(2...4)
                    .padding(12)
                    .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.top, 14)

                if let error = store.submitError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.top, 8)
                }

                if reason == "coach_no_show" {
                    Button {
                        reportNoShow()
                    } label: {
                        HStack {
                            if reportingNoShow { ProgressView().padding(.trailing, 4) }
                            Text("Report no-show")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.red)
                    }
                    .padding(.top, 14)
                    .disabled(reportingNoShow)
                }
            } footer: {
                PrimaryStepButton(title: "Close session", disabled: reason == nil) {
                    store.recordOutcome(.didNotHappen, reason: reason,
                                        note: note.isEmpty ? nil : note)
                    resolved = "Session closed"
                }
                QuietStepButton(title: "Contact support") {
                    store.recordOutcome(.needsHelp, reason: reason,
                                        note: note.isEmpty ? nil : note)
                    resolved = "We're on it — support will follow up"
                }
            }
        }
    }

    private func reportNoShow() {
        reportingNoShow = true
        Task {
            store.recordOutcome(.didNotHappen, reason: reason, note: note.isEmpty ? nil : note)
            let ok = await store.reportNoShow()
            reportingNoShow = false
            if ok {
                app.didWrite()
                resolved = "No-show reported"
            }
        }
    }
}

// MARK: - I need help

private struct HelpStepView: View {
    @Bindable var store: ReviewFlowStore
    let onClose: () -> Void

    @State private var category: String?
    @State private var note = ""
    @State private var sent = false

    private let categories: [(String, String)] = [
        ("unsafe", "Unsafe behavior"),
        ("harassment", "Harassment"),
        ("misleading", "Misleading service"),
        ("payment", "Payment issue"),
        ("injury", "Injury or emergency"),
        ("other", "Other"),
    ]

    var body: some View {
        if sent {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.accent)
                Text("Support has your report")
                    .font(.title3.weight(.semibold))
                Text("You don't need to leave a public review. Someone will follow up soon.")
                    .font(.subheadline)
                    .foregroundStyle(Color(.secondaryLabel))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Spacer()
                Button {
                    onClose()
                } label: {
                    Text("Done")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Theme.forest, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .background(Color(.systemBackground))
            .navigationBarBackButtonHidden()
            .sensoryFeedback(.success, trigger: sent)
        } else {
            StepScaffold(title: "What do you need help with?",
                         subtitle: "This goes to the Droma team, not to \(store.coachFirstName).") {
                VStack(spacing: 2) {
                    ForEach(categories, id: \.0) { value, label in
                        Button {
                            category = value
                        } label: {
                            HStack {
                                Text(label)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(Color(.label))
                                Spacer()
                                Image(systemName: category == value
                                      ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(category == value
                                                     ? Theme.accent : Color(.systemGray3))
                            }
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .bottom) { Divider().opacity(0.6) }
                    }
                }
                .padding(.top, 10)

                TextField("Tell us what happened (optional)", text: $note, axis: .vertical)
                    .font(.subheadline)
                    .lineLimit(3...6)
                    .padding(12)
                    .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.top, 14)
            } footer: {
                PrimaryStepButton(title: "Send to support", disabled: category == nil) {
                    store.recordOutcome(.needsHelp, reason: category,
                                        note: note.isEmpty ? nil : note)
                    sent = true
                }
            }
        }
    }
}

// MARK: - Step 1: rating

private struct RatingStepView: View {
    @Bindable var store: ReviewFlowStore
    @Binding var path: [ReviewStage]

    private let labels = ["Poor", "Disappointing", "Okay", "Very good", "Excellent"]

    var body: some View {
        StepScaffold(title: "How was your session with \(store.coachFirstName)?") {
            VStack(spacing: 14) {
                StarRatingInput(rating: $store.draft.rating)
                    .padding(.top, 34)
                Text(store.draft.rating >= 1 ? labels[store.draft.rating - 1] : " ")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color(.secondaryLabel))
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.15), value: store.draft.rating)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        } footer: {
            PrimaryStepButton(title: "Continue", disabled: store.draft.rating < 1) {
                Analytics.track(Analytics.reviewRatingSelected,
                                ["rating": "\(store.draft.rating)"])
                path.append(.text)
            }
        }
    }
}

// MARK: - Step 2: written review + private book-again

private struct TextStepView: View {
    @Bindable var store: ReviewFlowStore
    @Binding var path: [ReviewStage]
    let onClose: () -> Void

    @FocusState private var editorFocused: Bool
    @State private var showHelp = false
    @State private var submitTick = 0

    private let limit = 500

    var body: some View {
        StepScaffold(title: "Share a little more",
                     subtitle: "What would you tell another player considering a session with \(store.coachFirstName)?") {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $store.draft.text)
                        .font(.subheadline)
                        .frame(minHeight: 120)
                        .padding(8)
                        .scrollContentBackground(.hidden)
                        .background(Color(.systemGray6),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .focused($editorFocused)
                        .onChange(of: store.draft.text) { _, new in
                            if new.count > limit {
                                store.draft.text = String(new.prefix(limit))
                            }
                        }
                    if store.draft.text.isEmpty {
                        Text("Optional — a sentence or two helps the most.")
                            .font(.subheadline)
                            .foregroundStyle(Color(.tertiaryLabel))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 16)
                            .allowsHitTesting(false)
                    }
                }
                if store.draft.text.count >= 400 {
                    Text("\(store.draft.text.count)/\(limit)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(store.draft.text.count >= limit
                                         ? .red : Color(.secondaryLabel))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }

                Text("Would you book \(store.coachFirstName) again?")
                    .font(.body.weight(.semibold))
                    .padding(.top, 18)
                Text("Just for Droma — this never appears on the profile.")
                    .font(.caption)
                    .foregroundStyle(Color(.secondaryLabel))
                HStack(spacing: 8) {
                    ForEach(WouldBookAgain.allCases) { option in
                        SelectableTagChip(
                            label: option.label,
                            selected: store.draft.wouldBookAgain == option
                        ) {
                            store.draft.wouldBookAgain = option
                        }
                    }
                }
                .padding(.top, 4)
                .sensoryFeedback(.selection, trigger: store.draft.wouldBookAgain)

                if store.draft.rating <= 2 {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Need help with this session?")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color(.secondaryLabel))
                        Button("Report a problem") { showHelp = true }
                            .font(.footnote.weight(.semibold))
                            .tint(Theme.accent)
                    }
                    .padding(.top, 18)
                }

                if let error = store.submitError {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Couldn't submit your review")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                        Text("Your answers are still here. Try again.")
                            .font(.footnote)
                            .foregroundStyle(Color(.secondaryLabel))
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(Color(.tertiaryLabel))
                    }
                    .padding(.top, 14)
                }
            }
            .padding(.top, 12)
        } footer: {
            VStack(spacing: 2) {
                Text("Your name, rating, and written review may appear publicly. Session messages and payment details stay private.")
                    .font(.caption2)
                    .foregroundStyle(Color(.tertiaryLabel))
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 6)
                PrimaryStepButton(
                    title: store.submitError == nil ? "Submit review" : "Try again",
                    disabled: store.draft.wouldBookAgain == nil,
                    busy: store.submitting
                ) {
                    submitTick += 1
                    editorFocused = false
                    Task {
                        await store.submitReview()
                        if store.submitted != nil {
                            path.append(.success)
                        }
                    }
                }
                QuietStepButton(title: "Not now", action: onClose)
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: submitTick)
        .sensoryFeedback(.error, trigger: store.submitError)
        .sheet(isPresented: $showHelp) {
            NavigationStack {
                HelpStepView(store: store) { showHelp = false }
            }
            .tint(Theme.accent)
            .presentationDetents([.large])
        }
    }
}

// MARK: - Success

private struct ReviewSuccessView: View {
    @Environment(AppState.self) private var app
    @Bindable var store: ReviewFlowStore
    let onBookAgain: (() -> Void)?
    let onClose: () -> Void

    @State private var celebrate = false

    private var held: Bool { store.submitted?.status == .pendingModeration }

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 52))
                .foregroundStyle(Theme.accent)
            Text("Review submitted")
                .font(.title2.bold())
            Text(held
                 ? "It will appear after a quick review."
                 : "Your feedback helps players choose the right coach.")
                .font(.subheadline)
                .foregroundStyle(Color(.secondaryLabel))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer()
            VStack(spacing: 6) {
                if let onBookAgain {
                    Button {
                        Analytics.track(Analytics.reviewBookAgainTapped)
                        onClose()
                        onBookAgain()
                    } label: {
                        Text("Book \(store.coachFirstName) again")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(Theme.forest, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    QuietStepButton(title: "Done", action: onClose)
                } else {
                    Button {
                        onClose()
                    } label: {
                        Text("Done")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(Theme.forest, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .background(Color(.systemBackground))
        .navigationBarBackButtonHidden()
        .sensoryFeedback(.success, trigger: celebrate)
        .onAppear {
            celebrate = true
            app.didWrite()
        }
    }
}

// MARK: - Reminder policy (pure logic; APNs lands in Phase 5)

/// The reminder schedule the push system should follow once
/// notifications exist. Kept as data so the server job and any
/// local scheduling agree on one policy.
enum ReviewReminderPolicy {
    static let offsets: [TimeInterval] = [30 * 60, 24 * 3600, 7 * 24 * 3600]
    static let maxReminders = 3
    static let window: TimeInterval = 14 * 24 * 3600

    /// Reminders stop the moment any of these is true.
    static func shouldStop(prompt: ReviewPrompt) -> Bool {
        prompt.reviewSubmitted
            || prompt.outcome == .didNotHappen
            || prompt.outcome == .needsHelp
            || !prompt.windowOpen
    }
}
