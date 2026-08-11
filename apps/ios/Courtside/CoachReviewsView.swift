import SwiftUI

// ============================================================
// All reviews for a coach: summary, service filter, sort, and
// an incrementally loaded list of the same public review rows
// used on the profile. Pushed inside the profile's stack.
// ============================================================

struct CoachReviewsView: View {
    @Environment(\.reviewRepository) private var repo
    @Environment(AppState.self) private var app

    let coach: CoachProfile
    let services: [CoachService]

    @State private var reviews: [PublicReview] = []
    @State private var filter: ListingType?
    @State private var sort: ReviewSort = .mostRecent
    @State private var loading = false
    @State private var exhausted = false
    @State private var error: String?
    @State private var reportedReview: PublicReview?
    @State private var respondTarget: PublicReview?

    private var isOwn: Bool { app.profile?.id == coach.id }

    private let pageSize = 20

    private var coachFirstName: String {
        String(coach.displayName.split(separator: " ").first ?? "")
    }

    /// Filter chips come from the services the coach actually offers.
    private var availableFilters: [(ListingType?, String)] {
        var chips: [(ListingType?, String)] = [(nil, "All services")]
        let types = Set(services.map(\.listingType))
        if types.contains(.lesson) { chips.append((.lesson, "Lessons")) }
        if types.contains(.paidHit) { chips.append((.paidHit, "Paid hitting")) }
        return chips
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                summaryHeader
                    .padding(.horizontal, 20)
                    .padding(.top, 6)

                if availableFilters.count > 2 {
                    filterRow
                        .padding(.top, 16)
                }

                Divider().opacity(0.6)
                    .padding(.top, 14)

                reviewList
                    .padding(.horizontal, 20)
            }
        }
        .scrollIndicators(.hidden)
        .background(Color(.systemBackground))
        .navigationTitle("Reviews")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort", selection: $sort) {
                        ForEach(ReviewSort.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .accessibilityLabel("Sort reviews")
            }
        }
        .task { await reload() }
        .onChange(of: filter) { Task { await reload() } }
        .onChange(of: sort) { Task { await reload() } }
        .sheet(item: $reportedReview) { review in ReportReviewSheet(review: review) }
        .sheet(item: $respondTarget) { review in
            CoachReviewResponseSheet(review: review) {
                Task { await reload() }
            }
        }
    }

    private var summaryHeader: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text((coach.avgRating ?? 0), format: .number.precision(.fractionLength(1)))
                    .font(.system(size: 38, weight: .bold))
                    .monospacedDigit()
                Text("\(coach.publishedReviewCount) verified review\(coach.publishedReviewCount == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(Color(.secondaryLabel))
            }
            RatingDistribution(counts: coach.starDistribution)
                .frame(maxWidth: .infinity)
        }
    }

    private var filterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableFilters, id: \.1) { value, label in
                    SelectableTagChip(label: label, selected: filter == value) {
                        filter = value
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    @ViewBuilder
    private var reviewList: some View {
        if let error {
            ContentUnavailableView {
                Label("Couldn't load reviews", systemImage: "wifi.slash")
            } description: {
                Text(error)
            } actions: {
                Button("Try again") { Task { await reload() } }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
            }
            .padding(.top, 30)
        } else if reviews.isEmpty && !loading {
            VStack(spacing: 8) {
                Text("No reviews for this service yet")
                    .font(.body.weight(.semibold))
                if filter != nil {
                    Button("View all reviews") { filter = nil }
                        .font(.subheadline.weight(.semibold))
                        .tint(Theme.accent)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 44)
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(reviews) { review in
                    ReviewRowView(
                        review: review,
                        coachFirstName: coachFirstName,
                        onReport: isOwn ? nil : { reportedReview = review },
                        onRespond: isOwn ? { respondTarget = review } : nil)
                    .padding(.vertical, 14)
                    .onAppear {
                        if review.id == reviews.last?.id { Task { await loadMore() } }
                    }
                    if review.id != reviews.last?.id {
                        Divider().opacity(0.6)
                    }
                }
                if loading {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .padding(.vertical, 18)
                }
            }
        }
    }

    private func reload() async {
        reviews = []
        exhausted = false
        error = nil
        await loadMore()
    }

    private func loadMore() async {
        guard !loading, !exhausted else { return }
        loading = true
        defer { loading = false }
        do {
            let page = try await repo.coachReviews(
                coachId: coach.id, serviceType: filter, sort: sort,
                offset: reviews.count, limit: pageSize)
            reviews.append(contentsOf: page)
            if page.count < pageSize { exhausted = true }
        } catch {
            self.error = friendlyReviewError(error)
        }
    }
}
