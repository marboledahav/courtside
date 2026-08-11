import SwiftUI

// ============================================================
// The coach's one public response to a review. One response per
// review, editable for 24 hours (server-enforced), deletable
// after. No threads — thank, clarify, stay professional.
// ============================================================

struct CoachReviewResponseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.reviewRepository) private var repo

    let review: PublicReview
    /// Called after a successful publish/update/delete so the page
    /// can reload the review list.
    var onChanged: () -> Void

    @State private var body_ = ""
    @State private var busy = false
    @State private var error: String?
    @State private var published = false

    private var isEdit: Bool { review.responseBody != nil }
    private let limit = 500

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Respond to \(review.reviewerName.split(separator: " ").first.map(String.init) ?? review.reviewerName)'s review")
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Thank the player, clarify context, or respond professionally. Your response appears publicly under the review.")
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                        .fixedSize(horizontal: false, vertical: true)

                    // The review being answered, for context.
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(review.reviewerName)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Stars(rating: review.rating)
                        }
                        if let text = review.writtenReview {
                            Text(text)
                                .font(.subheadline)
                                .foregroundStyle(Color(.secondaryLabel))
                        }
                    }
                    .padding(14)
                    .background(Color(.systemGray6),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.top, 10)

                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $body_)
                            .font(.subheadline)
                            .frame(minHeight: 130)
                            .padding(8)
                            .scrollContentBackground(.hidden)
                            .background(Color(.systemGray6),
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .onChange(of: body_) { _, new in
                                if new.count > limit { body_ = String(new.prefix(limit)) }
                            }
                        if body_.isEmpty {
                            Text("Write your response…")
                                .font(.subheadline)
                                .foregroundStyle(Color(.tertiaryLabel))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 16)
                                .allowsHitTesting(false)
                        }
                    }
                    .padding(.top, 12)

                    if body_.count >= 400 {
                        Text("\(body_.count)/\(limit)")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(body_.count >= limit ? .red : Color(.secondaryLabel))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }

                    if isEdit {
                        Text("Responses can be edited for 24 hours after publishing.")
                            .font(.caption)
                            .foregroundStyle(Color(.tertiaryLabel))
                            .padding(.top, 4)
                    }

                    if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.top, 6)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                if isEdit {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("Delete response", role: .destructive, action: deleteResponse)
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: publish) {
                    Group {
                        if busy {
                            ProgressView().tint(.white)
                        } else {
                            Text(isEdit ? "Update response" : "Publish response")
                        }
                    }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(trimmed.isEmpty ? Color(.systemGray3) : Theme.forest,
                                in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(trimmed.isEmpty || busy)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(Color(.systemBackground))
            }
        }
        .tint(Theme.accent)
        .presentationDetents([.large])
        .sensoryFeedback(.success, trigger: published)
        .onAppear {
            if let existing = review.responseBody { body_ = existing }
        }
    }

    private var trimmed: String {
        body_.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func publish() {
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                if isEdit, let responseId = review.responseId {
                    try await repo.updateCoachResponse(responseId: responseId, body: trimmed)
                } else {
                    try await repo.submitCoachResponse(reviewId: review.id, body: trimmed)
                }
                Analytics.track(Analytics.coachResponseSubmitted)
                published = true
                onChanged()
                dismiss()
            } catch {
                self.error = friendlyReviewError(error)
            }
        }
    }

    private func deleteResponse() {
        guard let responseId = review.responseId else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await repo.deleteCoachResponse(responseId: responseId)
                onChanged()
                dismiss()
            } catch {
                self.error = friendlyReviewError(error)
            }
        }
    }
}
