import SwiftUI

// ============================================================
// Shared review building blocks. Same flat language as the
// dashboard: white surface, black text, cool-gray secondary,
// faint dividers. Stars render in ink — never yellow, nothing
// off-palette.
// ============================================================

// MARK: - Stars (display)

struct Stars: View {
    let rating: Int
    var size: CGFloat = 12
    var spacing: CGFloat = 2

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(1...5, id: \.self) { i in
                Image(systemName: i <= rating ? "star.fill" : "star")
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(i <= rating ? Color(.label) : Color(.systemGray4))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(rating) out of 5 stars")
    }
}

// MARK: - Stars (input)

struct StarRatingInput: View {
    @Binding var rating: Int
    var starSize: CGFloat = 42

    var body: some View {
        HStack(spacing: 14) {
            ForEach(1...5, id: \.self) { i in
                Button {
                    rating = i
                } label: {
                    Image(systemName: i <= rating ? "star.fill" : "star")
                        .font(.system(size: starSize, weight: .regular))
                        .foregroundStyle(i <= rating ? Color(.label) : Color(.systemGray3))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(i) star\(i == 1 ? "" : "s")")
                .accessibilityAddTraits(i <= rating ? [.isSelected] : [])
            }
        }
        .sensoryFeedback(.selection, trigger: rating)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Rating")
        .accessibilityValue(rating == 0 ? "None selected" : "\(rating) of 5")
    }
}

// MARK: - Distribution

struct RatingDistribution: View {
    /// Counts for 5★ down to 1★.
    let counts: [Int]

    private var total: Int { max(counts.reduce(0, +), 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(0..<5, id: \.self) { i in
                HStack(spacing: 8) {
                    Text("\(5 - i)")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(Color(.secondaryLabel))
                        .frame(width: 10, alignment: .trailing)
                    Image(systemName: "star.fill")
                        .font(.system(size: 8))
                        .foregroundStyle(Color(.systemGray3))
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(.systemGray5))
                            Capsule().fill(Theme.forest)
                                .frame(width: max(
                                    counts[i] > 0 ? 4 : 0,
                                    geo.size.width * CGFloat(counts[i]) / CGFloat(total)))
                        }
                    }
                    .frame(height: 5)
                    Text("\(counts[i])")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Color(.secondaryLabel))
                        .frame(width: 26, alignment: .trailing)
                }
                .accessibilityElement()
                .accessibilityLabel("\(5 - i) star: \(counts[i]) reviews")
            }
        }
    }
}

// MARK: - Tag chips

/// Simple wrapping layout for chip rows.
struct WrapLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Selectable chip, matching the composer's editor chips: green
/// when selected, quiet gray otherwise.
struct SelectableTagChip: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(selected ? .white : Color(.label))
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color(.systemGray6)),
                            in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// Static chip for displaying tags on a published review.
struct TagChip: View {
    let label: String
    var body: some View {
        Text(label)
            .font(.caption.weight(.medium))
            .foregroundStyle(Color(.label))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(.systemGray6), in: Capsule())
    }
}

// MARK: - Review row

/// The public review component used on the coach profile and the
/// all-reviews page. Month precision, verified-session labeling,
/// optional coach response, overflow for report/copy.
struct ReviewRowView: View {
    let review: PublicReview
    let coachFirstName: String
    var onReport: (() -> Void)? = nil
    /// Present when the viewer is the reviewed coach: respond once,
    /// or manage an existing response.
    var onRespond: (() -> Void)? = nil

    private var verifiedLine: String {
        let service = review.serviceLabel.lowercased()
        if let month = review.monthLabel {
            return "Verified \(service) · \(month)"
        }
        return "Verified \(service)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                InitialAvatar(name: review.reviewerName, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(review.reviewerName)
                        .font(.subheadline.weight(.semibold))
                    Text(verifiedLine)
                        .font(.caption)
                        .foregroundStyle(Color(.secondaryLabel))
                }
                Spacer()
                Stars(rating: review.rating)
                if onReport != nil || onRespond != nil {
                    Menu {
                        if let onRespond {
                            Button(review.responseBody == nil ? "Respond" : "Edit response",
                                   systemImage: "arrowshape.turn.up.left") {
                                onRespond()
                            }
                        }
                        if let onReport {
                            Button("Report review", systemImage: "flag", role: .destructive) {
                                onReport()
                            }
                        }
                        Button("Copy review link", systemImage: "link") {
                            UIPasteboard.general.string = "https://droma.app/r/\(review.id.uuidString.lowercased())"
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color(.secondaryLabel))
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                }
            }

            if !review.publicTags.isEmpty {
                Text(review.publicTags.joined(separator: " · "))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.accent)
            }

            if let text = review.writtenReview {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(Color(.label))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let response = review.responseBody {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Response from \(coachFirstName)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(.secondaryLabel))
                    Text(response)
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 12)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color(.systemGray4))
                        .frame(width: 2)
                        .clipShape(Capsule())
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Report review dialog plumbing

struct ReportReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.reviewRepository) private var repo

    let review: PublicReview
    @State private var reason: String?
    @State private var note = ""
    @State private var busy = false
    @State private var done = false
    @State private var error: String?

    private let reasons: [(String, String)] = [
        ("unrelated", "Not about this session"),
        ("harassment", "Harassment or hate"),
        ("private_info", "Shares private information"),
        ("spam", "Spam or misleading"),
        ("other", "Something else"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                if done {
                    Section {
                        Label("Thanks — our team will take a look.",
                              systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Theme.accent)
                    }
                } else {
                    Section("Why are you reporting this review?") {
                        ForEach(reasons, id: \.0) { value, label in
                            Button {
                                reason = value
                            } label: {
                                HStack {
                                    Text(label).foregroundStyle(Color(.label))
                                    Spacer()
                                    if reason == value {
                                        Image(systemName: "checkmark")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(Theme.accent)
                                    }
                                }
                            }
                        }
                    }
                    Section {
                        TextField("Anything else we should know? (optional)",
                                  text: $note, axis: .vertical)
                            .lineLimit(2...5)
                    }
                    if let error {
                        Section { Text(error).font(.footnote).foregroundStyle(.red) }
                    }
                    Section {
                        Button(action: submit) {
                            HStack {
                                Spacer()
                                if busy { ProgressView() } else { Text("Report review").bold() }
                                Spacer()
                            }
                        }
                        .disabled(reason == nil || busy)
                    }
                }
            }
            .navigationTitle("Report review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(done ? "Done" : "Cancel") { dismiss() }
                }
            }
        }
        .tint(Theme.accent)
        .presentationDetents([.medium, .large])
    }

    private func submit() {
        guard let reason else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                try await repo.reportReview(reviewId: review.id, reason: reason,
                                            note: note.isEmpty ? nil : note)
                Analytics.track(Analytics.reviewReported, ["reason": reason])
                done = true
            } catch {
                self.error = friendlyReviewError(error)
            }
        }
    }
}
