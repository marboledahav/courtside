import SwiftUI

// ============================================================
// DEBUG-only state gallery: every product state of the coach
// profile + review system on fixture data, without needing the
// right database rows. Launch with REVIEW_GALLERY=1.
// ============================================================

struct ReviewGalleryView: View {
    private let world = FixtureWorld.shared
    @State private var flowSession: UUID?
    @State private var coachSheet: UUID?

    var body: some View {
        NavigationStack {
            List {
                Section("Coach profiles") {
                    galleryRow("Established coach", "Maya · 4.9 · 48 reviews, 3 services") {
                        coachSheet = world.mayaId
                    }
                    galleryRow("New coach", "Daniel · no reviews, one service, no times") {
                        coachSheet = world.danielId
                    }
                    galleryRow("Mixed reviews", "Priya · 4.3 with a coach response") {
                        coachSheet = world.priyaId
                    }
                    galleryRow("Own coach profile", "Edit profile + manage services") {
                        coachSheet = world.ownId
                    }
                    galleryRow("Blocked coach", "Profile unavailable state") {
                        coachSheet = world.blockedId
                    }
                }
                Section("Post-session review") {
                    galleryRow("Review-eligible session", "Full outcome → rating → tags → text") {
                        flowSession = world.eligibleSession
                    }
                    galleryRow("Cancelled session", "Routes to resolution, review blocked") {
                        flowSession = world.cancelledSession
                    }
                    galleryRow("No-show session", "Reported no-show state") {
                        flowSession = world.noShowSession
                    }
                    galleryRow("Submission failure", "First submit fails, draft preserved") {
                        flowSession = world.failingSession
                    }
                    galleryRow("Pending moderation", "Submits, held for a quick review") {
                        flowSession = world.moderationSession
                    }
                }
            }
            .navigationTitle("Review states")
        }
        .tint(Theme.accent)
        .environment(\.coachRepository, FixtureCoachRepository(world: world))
        .environment(\.reviewRepository, FixtureReviewRepository(world: world))
        .sheet(item: $flowSession) { session in
            PostSessionReviewFlow(sessionId: session)
                .environment(\.reviewRepository, FixtureReviewRepository(world: world))
                .presentationDetents([.large])
        }
        .sheet(item: $coachSheet) { coach in
            CoachProfileView(coachId: coach,
                             viewerOverride: coach == world.ownId ? world.ownId : nil)
                .environment(\.coachRepository, FixtureCoachRepository(world: world))
                .environment(\.reviewRepository, FixtureReviewRepository(world: world))
        }
    }

    private func galleryRow(_ title: String, _ subtitle: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color(.label))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Color(.secondaryLabel))
            }
            .padding(.vertical, 2)
        }
    }
}

extension UUID: @retroactive Identifiable {
    public var id: UUID { self }
}
