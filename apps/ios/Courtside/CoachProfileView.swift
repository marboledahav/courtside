import SwiftUI

// ============================================================
// Public coach profile — one continuous white surface, flat
// sections, faint dividers. Answers, in order: who is this,
// can I trust them, what can I book, what does it cost, when
// and where, what do verified clients say, what do I do next.
//
// Presented as a sheet root (it brings its own NavigationStack);
// the all-reviews page pushes inside it.
// ============================================================

struct CoachProfileView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.coachRepository) private var coachRepo
    @Environment(\.reviewRepository) private var reviewRepo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let coachId: UUID
    /// Route to the court page (wired when presented over the map shell).
    var onOpenCourt: ((UUID) -> Void)? = nil
    /// Route to the find-a-coach composer when no times are posted.
    var onRequestTime: (() -> Void)? = nil
    /// Fixture/gallery hook: pretend this viewer id is signed in.
    var viewerOverride: UUID? = nil

    @State private var profile: CoachProfile?
    @State private var services: [CoachService] = []
    @State private var windows: [CoachAvailabilityWindow] = []
    @State private var places: [CoachPlace] = []
    @State private var previewReviews: [PublicReview] = []
    @State private var courts: [Court] = []
    @State private var hasBookedBefore = false
    @State private var blocked = false
    @State private var loaded = false
    @State private var loadError: String?

    @State private var bioExpanded = false
    @State private var scrolledPastHeader = false
    @State private var bookTick = 0

    @State private var selectedService: CoachService?
    @State private var composerWindow: CoachAvailabilityWindow?
    @State private var showBooking = false
    @State private var showRequestInfo = false
    @State private var showReport = false
    @State private var showBlockConfirm = false
    @State private var showEditProfile = false
    @State private var showServicesManager = false
    @State private var reportedReview: PublicReview?
    @State private var respondTarget: PublicReview?

    private var isOwn: Bool { (viewerOverride ?? app.profile?.id) == coachId }
    private var firstName: String {
        profile.map { String($0.displayName.split(separator: " ").first ?? "") } ?? ""
    }

    var body: some View {
        NavigationStack {
            Group {
                if blocked {
                    blockedState
                } else if let profile {
                    loadedBody(profile)
                } else if let loadError {
                    errorState(loadError)
                } else if loaded {
                    unavailableState
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color(.systemBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
        }
        .tint(Theme.accent)
        .task { await load() }
        .sensoryFeedback(.impact(weight: .light), trigger: bookTick)
        .sheet(item: $selectedService) { service in
            ServiceDetailSheet(
                service: service,
                coachFirstName: firstName,
                windows: windows.filter { $0.listing.type == service.listingType },
                onBook: { window in
                    selectedService = nil
                    book(window)
                },
                onRequestTime: {
                    selectedService = nil
                    requestTime()
                })
        }
        .sheet(isPresented: $showBooking) {
            BookingSheet(
                coachFirstName: firstName,
                services: services,
                windows: windows,
                onBook: { window in
                    showBooking = false
                    book(window)
                },
                onRequestTime: {
                    showBooking = false
                    requestTime()
                })
        }
        .sheet(item: $composerWindow) { window in
            ListingDetailSheet(listing: window.listing, courts: courts)
                .presentationDetents([.height(440), .large])
        }
        .sheet(isPresented: $showRequestInfo) { RequestTimeSheet(coachFirstName: firstName) }
        .sheet(isPresented: $showReport) {
            ReportProfileSheet(coachId: coachId, coachName: profile?.displayName ?? "this player")
        }
        .sheet(item: $reportedReview) { review in ReportReviewSheet(review: review) }
        .sheet(item: $respondTarget) { review in
            CoachReviewResponseSheet(review: review) {
                Task {
                    previewReviews = (try? await reviewRepo.coachReviews(
                        coachId: coachId, serviceType: nil, sort: .mostRecent,
                        offset: 0, limit: 3)) ?? previewReviews
                }
            }
        }
        .sheet(isPresented: $showEditProfile) { ProfileView() }
        .sheet(isPresented: $showServicesManager) {
            CoachServicesManager(services: $services)
        }
        .confirmationDialog(
            "Block \(firstName)?", isPresented: $showBlockConfirm, titleVisibility: .visible
        ) {
            Button("Block user", role: .destructive) {
                Task {
                    try? await coachRepo.block(coachId)
                    blocked = true
                }
            }
        } message: {
            Text("You won't see each other's listings, and neither of you will be able to book or review the other.")
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.backward")
            }
            .accessibilityLabel("Back")
        }
        if !blocked, profile != nil {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: profileURL) {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share profile")
                Menu {
                    if !isOwn {
                        Button("Report profile", systemImage: "flag", role: .destructive) {
                            showReport = true
                        }
                        Button("Block user", systemImage: "hand.raised", role: .destructive) {
                            showBlockConfirm = true
                        }
                    }
                    Button("Copy profile link", systemImage: "link") {
                        UIPasteboard.general.string = profileURL.absoluteString
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("More options")
            }
        }
    }

    private var profileURL: URL {
        URL(string: "https://droma.app/coach/\(coachId.uuidString.lowercased())")!
    }

    // MARK: Loaded page

    private func loadedBody(_ profile: CoachProfile) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                CoachProfileHeader(profile: profile)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                primaryAction
                    .padding(.horizontal, 20)
                    .padding(.top, 22)

                Group {
                    sectionGap
                    CoachServicesSection(services: services) { service in
                        Analytics.track(Analytics.coachServiceSelected,
                                        ["service_type": service.listingType.rawValue])
                        selectedService = service
                    }
                    sectionGap
                    CoachAvailabilitySection(
                        coachFirstName: firstName,
                        windows: windows,
                        onSelect: { window in
                            Analytics.track(Analytics.coachAvailabilitySelected)
                            book(window)
                        },
                        onRequestTime: { requestTime() })
                    sectionGap
                    CoachAboutSection(profile: profile, bioExpanded: $bioExpanded)
                    if hasPlaces {
                        sectionGap
                        placesSection
                    }
                    sectionGap
                    reviewSection(profile)
                }
                .padding(.horizontal, 20)

                Color.clear.frame(height: 24)
            }
        }
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Bool.self) { geo in
            geo.contentOffset.y + geo.contentInsets.top > 340
        } action: { _, past in
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                scrolledPastHeader = past
            }
        }
        .safeAreaInset(edge: .bottom) {
            if scrolledPastHeader {
                floatingBar
                    .transition(reduceMotion ? .opacity :
                        .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onAppear {
            Analytics.track(Analytics.coachProfileViewed)
        }
    }

    private var sectionGap: some View {
        Divider().opacity(0.6).padding(.vertical, 17)
    }

    // MARK: Actions

    /// One strong action, contextually correct.
    private var primaryLabel: String {
        if isOwn { return "Edit profile" }
        if windows.isEmpty { return "Request a time" }
        return hasBookedBefore ? "Book again" : "View availability"
    }

    private func primaryTap() {
        bookTick += 1
        if isOwn { showEditProfile = true; return }
        Analytics.track(Analytics.coachBookingStarted, ["entry": "profile_cta"])
        if windows.isEmpty { requestTime(); return }
        // A single service with a single window goes straight to the
        // request composer; anything richer gets the booking sheet.
        if services.count <= 1, windows.count == 1, let only = windows.first {
            book(only)
        } else {
            showBooking = true
        }
    }

    private var primaryAction: some View {
        VStack(spacing: 10) {
            Button(action: primaryTap) {
                Text(primaryLabel)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Theme.forest, in: Capsule())
            }
            .buttonStyle(.plain)
            if isOwn {
                Button {
                    showServicesManager = true
                } label: {
                    Text("Manage services")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Color(.systemGray6), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// The booking action stays visible once the inline button has
    /// scrolled away — a floating glass control, the one piece of
    /// chrome on the page.
    private var floatingBar: some View {
        Button(action: primaryTap) {
            Text(primaryLabel)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Theme.forest, in: Capsule())
                .glass(in: Capsule())
                .shadow(color: .black.opacity(0.16), radius: 14, y: 5)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    private func book(_ window: CoachAvailabilityWindow) {
        bookTick += 1
        Analytics.track(Analytics.coachBookingStarted,
                        ["service_type": window.listing.type.rawValue])
        composerWindow = window
    }

    private func requestTime() {
        if let onRequestTime {
            dismiss()
            onRequestTime()
        } else {
            showRequestInfo = true
        }
    }

    // MARK: Places

    private var hasPlaces: Bool {
        !places.isEmpty || profile?.homeAreaLabel != nil
    }

    private var placesSection: some View {
            VStack(alignment: .leading, spacing: 4) {
                CoachSectionLabel("PLACES")
                ForEach(places) { place in
                    let court = courts.first { $0.id == place.courtId }
                    Button {
                        if let court, let onOpenCourt {
                            dismiss()
                            onOpenCourt(court.id)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.subheadline)
                                .foregroundStyle(Color(.secondaryLabel))
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(place.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Color(.label))
                                Text("\(place.uses) session\(place.uses == 1 ? "" : "s") hosted")
                                    .font(.caption)
                                    .foregroundStyle(Color(.secondaryLabel))
                            }
                            Spacer()
                            if court != nil && onOpenCourt != nil {
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color(.tertiaryLabel))
                            }
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(court == nil || onOpenCourt == nil)
                }
                if let area = profile?.homeAreaLabel {
                    HStack(spacing: 12) {
                        Image(systemName: "location")
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                            .frame(width: 22)
                        Text("\(area) and nearby")
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                    }
                    .padding(.vertical, 8)
                }
            }
    }

    // MARK: Reviews section

    private func reviewSection(_ profile: CoachProfile) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            CoachSectionLabel("REVIEWS")
            if profile.publishedReviewCount == 0 {
                VStack(alignment: .leading, spacing: 5) {
                    Text("New to Droma")
                        .font(.title3.weight(.semibold))
                    Text("\(firstName) hasn't received a verified review yet. Reviews appear here after completed sessions.")
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            } else {
                CoachReviewSummary(profile: profile)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(previewReviews.prefix(3)) { review in
                        ReviewRowView(
                            review: review,
                            coachFirstName: firstName,
                            onReport: isOwn ? nil : { reportedReview = review },
                            onRespond: isOwn ? { respondTarget = review } : nil)
                        .padding(.vertical, 12)
                        if review.id != previewReviews.prefix(3).last?.id {
                            Divider().opacity(0.6)
                        }
                    }
                }
                NavigationLink {
                    CoachReviewsView(coach: profile, services: services)
                        .onAppear { Analytics.track(Analytics.reviewsOpened) }
                } label: {
                    Text("See all \(profile.publishedReviewCount) reviews")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color(.label))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Color(.systemGray6), in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
    }

    // MARK: Empty / error states

    private var blockedState: some View {
        ContentUnavailableView {
            Label("Profile unavailable", systemImage: "hand.raised")
        } description: {
            Text("You can't view this profile.")
        }
    }

    private var unavailableState: some View {
        ContentUnavailableView {
            Label("Not offering sessions", systemImage: "figure.tennis")
        } description: {
            Text("This player isn't offering coaching or paid sessions right now.")
        }
    }

    private func errorState(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Couldn't load profile", systemImage: "wifi.slash")
        } description: {
            Text(message)
        } actions: {
            Button("Try again") {
                loadError = nil
                loaded = false
                Task { await load() }
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
        }
    }

    // MARK: Load

    private func load() async {
        do {
            if try await coachRepo.isBlocked(coachId) {
                blocked = true
                loaded = true
                return
            }
            async let profileTask = coachRepo.coachProfile(coachId)
            async let servicesTask = coachRepo.services(coachId)
            async let windowsTask = coachRepo.availability(coachId)
            async let placesTask = coachRepo.places(coachId)
            async let reviewsTask = reviewRepo.coachReviews(
                coachId: coachId, serviceType: nil, sort: .mostRecent, offset: 0, limit: 3)
            profile = try await profileTask
            services = try await servicesTask
            windows = try await windowsTask
            places = try await placesTask
            previewReviews = try await reviewsTask
            hasBookedBefore = isOwn ? false :
                (try? await coachRepo.hasCompletedSession(with: coachId)) ?? false
            courts = (try? await Api.courts()) ?? []
            loaded = true
        } catch {
            loadError = friendlyReviewError(error)
        }
    }
}

// MARK: - Section label

struct CoachSectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color(.secondaryLabel))
            .kerning(0.5)
    }
}

// MARK: - Header

struct CoachProfileHeader: View {
    let profile: CoachProfile

    var body: some View {
        VStack(spacing: 0) {
            InitialAvatar(name: profile.displayName, size: 92,
                          expertise: profile.offersLessons)
                .padding(.bottom, 14)

            Text(profile.displayName)
                .font(.system(size: 26, weight: .bold))
                .multilineTextAlignment(.center)

            Text([profile.roleLabel, profile.homeAreaLabel].compactMap(\.self)
                    .joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(Color(.secondaryLabel))
                .padding(.top, 3)

            if let avg = profile.avgRating, profile.publishedReviewCount > 0 {
                HStack(spacing: 5) {
                    Text(avg, format: .number.precision(.fractionLength(1)))
                        .font(.body.weight(.semibold))
                    Image(systemName: "star.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text("·")
                        .foregroundStyle(Color(.secondaryLabel))
                    Text("\(profile.publishedReviewCount) review\(profile.publishedReviewCount == 1 ? "" : "s")")
                        .font(.body)
                        .foregroundStyle(Color(.secondaryLabel))
                }
                .padding(.top, 10)
                .accessibilityElement()
                .accessibilityLabel("Rated \(avg.formatted(.number.precision(.fractionLength(1)))) out of 5 from \(profile.publishedReviewCount) reviews")
            }

            VStack(spacing: 3) {
                if let response = profile.responseTimeLabel {
                    Text(response)
                }
                if profile.completedPaidSessions > 0 {
                    Text("\(profile.completedPaidSessions) completed session\(profile.completedPaidSessions == 1 ? "" : "s")")
                }
            }
            .font(.footnote)
            .foregroundStyle(Color(.secondaryLabel))
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Services

struct CoachServicesSection: View {
    let services: [CoachService]
    let onSelect: (CoachService) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoachSectionLabel("SERVICES")
            if services.isEmpty {
                Text("No services listed yet.")
                    .font(.subheadline)
                    .foregroundStyle(Color(.secondaryLabel))
                    .padding(.vertical, 8)
            }
            ForEach(services) { service in
                Button {
                    onSelect(service)
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(service.name)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color(.label))
                            if let summary = service.summary {
                                Text(summary)
                                    .font(.subheadline)
                                    .foregroundStyle(Color(.secondaryLabel))
                                    .lineLimit(2)
                            }
                            (Text("\(service.durationLabel) · ")
                                .foregroundStyle(Color(.secondaryLabel))
                             + Text(service.priceLabel)
                                .foregroundStyle(Color(.label))
                                .fontWeight(.semibold))
                                .font(.footnote)
                                .padding(.top, 1)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color(.tertiaryLabel))
                    }
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if service.id != services.last?.id {
                    Divider().opacity(0.6)
                }
            }
        }
    }
}

// MARK: - Availability

struct CoachAvailabilitySection: View {
    let coachFirstName: String
    let windows: [CoachAvailabilityWindow]
    let onSelect: (CoachAvailabilityWindow) -> Void
    let onRequestTime: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoachSectionLabel("NEXT AVAILABILITY")
            if windows.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("No times posted right now")
                        .font(.body.weight(.semibold))
                    Text("Request a time and \(coachFirstName) can respond with an option that works.")
                        .font(.subheadline)
                        .foregroundStyle(Color(.secondaryLabel))
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Request a time", action: onRequestTime)
                        .font(.subheadline.weight(.semibold))
                        .tint(Theme.accent)
                        .padding(.top, 2)
                }
                .padding(.top, 8)
            } else {
                ForEach(windows) { window in
                    Button {
                        onSelect(window)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(window.dayLabel)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color(.label))
                                Text("\(window.timeLabel) · \(window.placeLabel)")
                                    .font(.subheadline)
                                    .foregroundStyle(Color(.secondaryLabel))
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color(.tertiaryLabel))
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if window.id != windows.last?.id {
                        Divider().opacity(0.6)
                    }
                }
            }
        }
    }
}

// MARK: - About / specialties / works with

struct CoachAboutSection: View {
    let profile: CoachProfile
    @Binding var bioExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let bio = profile.bio, !bio.isEmpty {
                CoachSectionLabel("ABOUT")
                Text(bio)
                    .font(.subheadline)
                    .lineSpacing(3)
                    .lineLimit(bioExpanded ? nil : 5)
                    .padding(.top, 8)
                if bio.count > 220 && !bioExpanded {
                    Button("Read more") { bioExpanded = true }
                        .font(.subheadline.weight(.semibold))
                        .tint(Theme.accent)
                        .padding(.top, 6)
                }
            }

            if let specialties = profile.specialties, !specialties.isEmpty {
                CoachSectionLabel("SPECIALTIES")
                    .padding(.top, profile.bio == nil ? 0 : 22)
                WrapLayout(spacing: 8) {
                    ForEach(specialties, id: \.self) { TagChip(label: $0) }
                }
                .padding(.top, 10)
            }

            if worksWithLines.count > 0 {
                CoachSectionLabel("WORKS WITH")
                    .padding(.top, 22)
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(worksWithLines, id: \.self) { line in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(Color(.systemGray4))
                                .frame(width: 4, height: 4)
                            Text(line)
                                .font(.subheadline)
                                .foregroundStyle(Color(.label))
                        }
                    }
                }
                .padding(.top, 10)
            }
        }
    }

    private var worksWithLines: [String] {
        var lines: [String] = []
        if let lo = profile.levelMin, let hi = profile.levelMax {
            lines.append("NTRP \(lo.asNtrp)–\(hi.asNtrp)")
        }
        if profile.beginnerFriendly == true { lines.append("Beginner-friendly") }
        switch profile.focus {
        case "recreational": lines.append("Recreational focus")
        case "competitive": lines.append("Competitive focus")
        case "both": lines.append("Recreational and competitive players")
        default: break
        }
        return lines
    }
}

// MARK: - Review summary

struct CoachReviewSummary: View {
    let profile: CoachProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 24) {
                VStack(alignment: .leading, spacing: 3) {
                    Text((profile.avgRating ?? 0),
                         format: .number.precision(.fractionLength(1)))
                        .font(.system(size: 42, weight: .bold))
                        .monospacedDigit()
                    Stars(rating: Int((profile.avgRating ?? 0).rounded()))
                    Text("\(profile.publishedReviewCount) verified review\(profile.publishedReviewCount == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(Color(.secondaryLabel))
                        .padding(.top, 2)
                }
                RatingDistribution(counts: profile.starDistribution)
                    .frame(maxWidth: .infinity)
            }
            if let tags = profile.topTags, !tags.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Frequently mentioned")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(.secondaryLabel))
                    WrapLayout(spacing: 8) {
                        ForEach(tags, id: \.self) { TagChip(label: $0) }
                    }
                }
                .padding(.top, 2)
            }
        }
    }
}

// MARK: - Booking sheet

/// "What do I do next" in one place: upcoming windows to book, or
/// the request-a-time path when nothing is posted.
struct BookingSheet: View {
    @Environment(\.dismiss) private var dismiss
    let coachFirstName: String
    let services: [CoachService]
    let windows: [CoachAvailabilityWindow]
    let onBook: (CoachAvailabilityWindow) -> Void
    let onRequestTime: () -> Void

    private func service(for window: CoachAvailabilityWindow) -> CoachService? {
        services.first { $0.listingType == window.listing.type }
    }

    var body: some View {
        NavigationStack {
            List {
                if windows.isEmpty {
                    Section {
                        Text("No times posted right now. Request a time and \(coachFirstName) can respond with an option that works.")
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                        Button("Request a time", action: onRequestTime)
                            .font(.body.weight(.semibold))
                            .tint(Theme.accent)
                    }
                } else {
                    Section("Upcoming times") {
                        ForEach(windows) { window in
                            Button {
                                onBook(window)
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(window.dayLabel) · \(window.timeLabel)")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Color(.label))
                                        Text([service(for: window)?.name ?? window.listing.type.label,
                                              window.placeLabel].joined(separator: " · "))
                                            .font(.caption)
                                            .foregroundStyle(Color(.secondaryLabel))
                                    }
                                    Spacer()
                                    if let price = window.listing.priceCents {
                                        Text(price.asPrice)
                                            .font(.subheadline.weight(.semibold))
                                    }
                                }
                            }
                        }
                    }
                    Section {
                        Button("None of these work — request a time", action: onRequestTime)
                            .font(.subheadline)
                            .tint(Theme.accent)
                    }
                }
            }
            .navigationTitle("Book \(coachFirstName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(Theme.accent)
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Service detail

struct ServiceDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let service: CoachService
    let coachFirstName: String
    let windows: [CoachAvailabilityWindow]
    let onBook: (CoachAvailabilityWindow) -> Void
    let onRequestTime: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(service.name)
                        .font(.title2.bold())
                    if let summary = service.summary {
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                            .padding(.top, 4)
                    }

                    HStack(spacing: 0) {
                        detailCell("Duration", service.durationLabel)
                        Rectangle()
                            .fill(Color(.systemGray5))
                            .frame(width: 1, height: 34)
                        detailCell("Price", service.priceLabel)
                        if let levels = service.levelsLabel {
                            Rectangle()
                                .fill(Color(.systemGray5))
                                .frame(width: 1, height: 34)
                            detailCell("Levels", levels)
                        }
                    }
                    .padding(.vertical, 18)

                    Divider().opacity(0.6)

                    if let details = service.details {
                        Text(details)
                            .font(.subheadline)
                            .lineSpacing(3)
                            .padding(.top, 16)
                    }

                    if let fees = service.courtFeePolicy {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "info.circle")
                                .font(.footnote)
                                .foregroundStyle(Color(.secondaryLabel))
                                .padding(.top, 1)
                            Text(fees)
                                .font(.footnote)
                                .foregroundStyle(Color(.secondaryLabel))
                        }
                        .padding(.top, 14)
                    }

                    CoachSectionLabel("AVAILABLE TIMES")
                        .padding(.top, 24)

                    if windows.isEmpty {
                        Text("No times posted for this service right now.")
                            .font(.subheadline)
                            .foregroundStyle(Color(.secondaryLabel))
                            .padding(.top, 8)
                        Button("Request a time", action: onRequestTime)
                            .font(.subheadline.weight(.semibold))
                            .tint(Theme.accent)
                            .padding(.top, 6)
                    } else {
                        ForEach(windows) { window in
                            Button {
                                onBook(window)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(window.dayLabel)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Color(.label))
                                        Text("\(window.timeLabel) · \(window.placeLabel)")
                                            .font(.caption)
                                            .foregroundStyle(Color(.secondaryLabel))
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color(.tertiaryLabel))
                                }
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if window.id != windows.last?.id {
                                Divider().opacity(0.6)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.accent)
        .presentationDetents([.medium, .large])
    }

    private func detailCell(_ label: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.subheadline.weight(.semibold))
            Text(label)
                .font(.caption)
                .foregroundStyle(Color(.secondaryLabel))
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Request-a-time fallback

/// Shown when no routing callback exists (fixtures, gallery).
struct RequestTimeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let coachFirstName: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Color(.secondaryLabel))
            Text("Request a time")
                .font(.title3.weight(.semibold))
            Text("Post what you're looking for and \(coachFirstName) can respond with a time that works — no back-and-forth chat needed.")
                .font(.subheadline)
                .foregroundStyle(Color(.secondaryLabel))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            Button {
                dismiss()
            } label: {
                Text("Got it")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Theme.forest, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.top, 8)
        }
        .padding(.vertical, 28)
        .presentationDetents([.height(300)])
    }
}

// MARK: - Report profile

struct ReportProfileSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.coachRepository) private var coachRepo

    let coachId: UUID
    let coachName: String
    @State private var reason: String?
    @State private var note = ""
    @State private var busy = false
    @State private var done = false
    @State private var error: String?

    private let reasons: [(String, String)] = [
        ("misleading", "Misleading profile or services"),
        ("inappropriate", "Inappropriate content"),
        ("safety", "Safety concern"),
        ("scam", "Spam or scam"),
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
                    Section("Why are you reporting \(coachName)?") {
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
                                if busy { ProgressView() } else { Text("Report profile").bold() }
                                Spacer()
                            }
                        }
                        .disabled(reason == nil || busy)
                    }
                }
            }
            .navigationTitle("Report profile")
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
                try await coachRepo.reportProfile(coachId, reason: reason,
                                                  note: note.isEmpty ? nil : note)
                done = true
            } catch {
                self.error = friendlyReviewError(error)
            }
        }
    }
}
