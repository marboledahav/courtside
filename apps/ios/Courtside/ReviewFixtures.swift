import Foundation
import SwiftUI

// ============================================================
// In-memory fixture world for the review + coach-profile
// feature. Real names, real prose, no lorem ipsum. Launch with
// REVIEW_FIXTURES=1 (DEBUG) to point the app here, or open the
// gallery with REVIEW_GALLERY=1 to walk every product state.
// ============================================================

/// All fixture state lives here. Mutations only happen from the
/// main actor in practice (repos are called by views), so the
/// unchecked-Sendable is a fixture-only convenience.
final class FixtureWorld: @unchecked Sendable {
    static let shared = FixtureWorld()

    // Stable ids so navigation and the gallery can reference them.
    let mayaId = UUID(uuidString: "f0000000-0000-0000-0000-00000000000a")!
    let danielId = UUID(uuidString: "f0000000-0000-0000-0000-00000000000b")!
    let priyaId = UUID(uuidString: "f0000000-0000-0000-0000-00000000000c")!
    let ownId = UUID(uuidString: "f0000000-0000-0000-0000-00000000000d")!
    let blockedId = UUID(uuidString: "f0000000-0000-0000-0000-00000000000e")!

    let eligibleSession = UUID(uuidString: "f1000000-0000-0000-0000-000000000001")!
    let cancelledSession = UUID(uuidString: "f1000000-0000-0000-0000-000000000002")!
    let noShowSession = UUID(uuidString: "f1000000-0000-0000-0000-000000000003")!
    let failingSession = UUID(uuidString: "f1000000-0000-0000-0000-000000000004")!
    let moderationSession = UUID(uuidString: "f1000000-0000-0000-0000-000000000005")!

    var profiles: [UUID: CoachProfile] = [:]
    var services: [UUID: [CoachService]] = [:]
    var windows: [UUID: [CoachAvailabilityWindow]] = [:]
    var places: [UUID: [CoachPlace]] = [:]
    var reviews: [UUID: [PublicReview]] = [:]
    var blocked: Set<UUID> = []
    var submittedReviews: [UUID: MyReview] = [:]
    var outcomes: [UUID: OutcomeKind] = [:]
    var failuresRemaining: [UUID: Int]
    var reportedNoShows: Set<UUID> = []

    private init() {
        failuresRemaining = [failingSession: 1]
        blocked = [blockedId]
        buildMaya()
        buildDaniel()
        buildPriya()
        buildOwn()
        buildBlockedCoach()
    }

    // MARK: Maya — the established coach (4.9 · 48 reviews)

    private func buildMaya() {
        var curated: [(Int, String, [String], String?, String?)] = []
        // (rating, reviewer, tags, text, coach response)
        curated = [
            (5, "Alice Baseline", ["Clear instruction", "On time", "Encouraging"],
             "Maya identified what was breaking down in my serve and gave me two adjustments I could immediately use. My toss finally lands in the same place twice.",
             "Thank you, Alice. You made a lot of progress during the session — keep that toss drill going."),
            (5, "Jordan Reyes", ["Personalized session", "Knowledgeable"],
             "I've taken lessons on and off for ten years and this was the first coach who watched me hit for five minutes before saying a word. Everything after that was specific to my game.",
             nil),
            (5, "Sam Whitfield", ["Clear instruction", "Good communication"],
             "Booked the match coaching session before my first league playoff. We built a plan around my opponent's backhand and it worked almost embarrassingly well.",
             "Congrats on the win, Sam — that backhand plan was all you executing."),
            (5, "Elena Petrova", ["Encouraging", "Well prepared"],
             "Maya had the court reserved, cones out, and a plan written down before I arrived. Fifty of the best minutes my forehand has ever had.",
             nil),
            (5, "Marcus Cole", ["Great hitting partner", "Good value"],
             "The paid hitting session is a steal. Heavy, consistent ball for ninety minutes with honest feedback between sets of drills.",
             nil),
            (5, "Dana Liu", ["Clear instruction", "On time"],
             "Showed up early, watched my warmup, and rebuilt my toss in an hour. I've stopped donating first serves to the fence.",
             nil),
            (5, "Priyanka Nair", ["Encouraging", "Personalized session"],
             "I was nervous coming back after knee surgery. Maya scaled everything to where I am now and never made it feel like a lesser session.",
             "It was a pleasure — smart, patient tennis is still winning tennis."),
            (5, "Tom Okada", ["Knowledgeable", "Good communication"],
             "Explains the why behind every drill. I finally understand what my kick serve is supposed to feel like, not just look like.",
             nil),
            (5, "Rachel Kim", ["Would book again", "On time"],
             "Third session and each one has built on the last. She keeps notes between lessons — it shows.",
             nil),
            (5, "Diego Fuentes", ["Great hitting partner"],
             "Needed match-pace hitting before a tournament and got exactly that. Point play in the last half hour was the best part.",
             nil),
            (5, "Hannah Sorensen", ["Clear instruction", "Encouraging"],
             "My daughter took lessons from Maya for two years; now it's my turn. Same patience, same standards, all adult knees.",
             nil),
            (5, "Will Turner", ["Good value", "Well prepared"],
             "Every minute had a purpose. Ended with two specific things to practice and a video clip of each.",
             nil),
            (5, "Grace Achebe", ["Good communication", "On time"],
             "Rescheduled once for rain and the replacement session was seamless. Communication before and after was instant.",
             nil),
            (4, "Peter Vance", ["Knowledgeable", "Clear instruction"],
             "Excellent technical eye. Occasionally we run long on one stroke — I'd trade a little depth for touching more of my game each session.",
             nil),
            (4, "Maria Gonzalez", ["Personalized session"],
             "Really strong lesson. The court we used was busy and we lost a few minutes waiting on the next one, but the coaching itself was top tier.",
             nil),
            (3, "Kenji Watanabe", [],
             "Solid fundamentals work, though the session felt closer to a group clinic template than the personalized plan I expected from the description.",
             "Thanks for the honest note, Kenji — I've reworked how I run first sessions since, and I'd love another shot at it."),
        ]

        let fillerNames = [
            "Nina Petros", "Caleb Wright", "Amara Diallo", "Josh Bern",
            "Sofia Marchetti", "Tyler Brooks", "Leah Goldman", "Andre Silva",
            "Mia Tanaka", "Chris Duffy", "Olivia Hart", "Raj Patel",
            "Emma Lindqvist", "Noah Fischer", "Isabella Cruz", "Ethan Park",
            "Zoe Ramirez", "Lucas Meyer", "Ava Thompson", "Ben Carter",
            "Chloe Nguyen", "Owen Marsh", "Lily Fontaine", "Jake Morrison",
            "Nora Haddad", "Felix Wagner", "Ruby Sinclair", "Adam Kowalski",
            "Ella Beaumont", "Theo Jansen", "Ivy Chen", "Max Romero",
        ]
        let fillerLines: [String?] = [
            "Exactly what a private lesson should be.",
            nil,
            "Serve is finally coming together. Booking monthly now.",
            nil, nil,
            "Great energy, great drills, zero wasted time.",
            nil,
            "Best coach I've worked with in Santa Monica.",
            nil, nil,
            "Patient with beginners without dumbing anything down.",
            nil,
        ]
        let tagPool = [
            ["Clear instruction"], ["On time", "Encouraging"], ["Knowledgeable"],
            ["Personalized session"], ["Good communication", "On time"],
            ["Would book again"], ["Great hitting partner"], ["Clear instruction", "Encouraging"],
        ]

        var rows: [PublicReview] = []
        let mayaServices = mayaServiceList()
        for (i, c) in curated.enumerated() {
            let service = mayaServices[i % 3]
            rows.append(fixtureReview(
                coach: mayaId, service: service, rating: c.0, reviewer: c.1,
                tags: c.0 >= 4 ? c.2 : [], text: c.3, response: c.4,
                author: "Maya", monthsAgo: i / 2, index: i))
        }
        for (i, name) in fillerNames.enumerated() {
            let rating = i < 30 ? 5 : 4
            let service = mayaServices[i % 2]
            rows.append(fixtureReview(
                coach: mayaId, service: service, rating: rating, reviewer: name,
                tags: tagPool[i % tagPool.count],
                text: fillerLines[i % fillerLines.count], response: nil,
                author: "Maya", monthsAgo: 1 + i / 4, index: 100 + i))
        }

        profiles[mayaId] = coachProfileRecord(
            id: mayaId, name: "Maya Rodriguez", area: "Santa Monica",
            bio: "USPTA-certified coach and former D1 player at UCLA. I coach technique you can trust under pressure — clean mechanics, clear patterns, and match habits that hold up when it's 4–4. Ten years coaching juniors through open-level adults.",
            offersLessons: true, offersPaidHits: true,
            lessonRate: 6500, paidHitRate: 4500,
            specialties: ["Serve", "Technique", "Match strategy", "Competitive preparation", "Fitness"],
            beginnerFriendly: true, levelMin: 2.5, levelMax: 5.5, focus: "both",
            reviews: rows, completed: 126, responseMinutes: 52, memberYearsAgo: 3)
        services[mayaId] = mayaServices
        reviews[mayaId] = rows
        windows[mayaId] = [
            fixtureWindow(owner: mayaId, name: "Maya Rodriguez", type: .lesson,
                          dayOffset: 1, startHour: 17, endHour: 20,
                          court: nil, price: 6500),
            fixtureWindow(owner: mayaId, name: "Maya Rodriguez", type: .lesson,
                          dayOffset: daysUntilSaturday(), startHour: 9, endHour: 13,
                          court: "Reed Park Tennis Courts", price: 6500),
            fixtureWindow(owner: mayaId, name: "Maya Rodriguez", type: .paidHit,
                          dayOffset: daysUntilSaturday() + 1, startHour: 8, endHour: 11,
                          court: "Marine Park Tennis Courts", price: 4500),
        ]
        places[mayaId] = [
            CoachPlace(coachId: mayaId, courtId: UUID(), name: "Reed Park Tennis Courts", uses: 41),
            CoachPlace(coachId: mayaId, courtId: UUID(), name: "Marine Park Tennis Courts", uses: 18),
            CoachPlace(coachId: mayaId, courtId: UUID(), name: "Ocean View Park Tennis Courts", uses: 7),
        ]
    }

    private func mayaServiceList() -> [CoachService] {
        [
            fixtureService(owner: mayaId, type: .lesson, name: "Private lesson",
                           summary: "One-on-one technical and match development",
                           details: "We start with ten minutes of live hitting so I can see your game, pick the highest-leverage fix together, and drill it until it holds up at rally pace. You leave with two clear pieces of homework and a short video of each.",
                           duration: 60, durationMax: nil, price: 6500, starting: false,
                           levels: "2.5–5.5", fees: "Court fees not included. Public courts are free or $8/hr.", sort: 0),
            fixtureService(owner: mayaId, type: .paidHit, name: "Paid hitting session",
                           summary: "Structured practice with a competitive player",
                           details: "Match-pace hitting with intent: depth targets, pattern play, and serve+1 situations. Ideal between lessons or in the two weeks before league matches.",
                           duration: 60, durationMax: 90, price: 4500, starting: true,
                           levels: "3.0–5.5", fees: "Court fees split when the court charges.", sort: 1),
            fixtureService(owner: mayaId, type: .lesson, name: "Match coaching",
                           summary: "Strategy, patterns, and match preparation",
                           details: "We play out real points and build a game plan around your strengths: shot selection, patterns you can repeat, and a routine for the moments between points. Best a week or two before an event.",
                           duration: 90, durationMax: nil, price: 8500, starting: false,
                           levels: "3.5–5.5", fees: "Court fees not included.", sort: 2),
        ]
    }

    // MARK: Daniel — new to Droma

    private func buildDaniel() {
        profiles[danielId] = coachProfileRecord(
            id: danielId, name: "Daniel Okafor", area: "Venice",
            bio: "High-performance junior coach for six years at a Florida academy, now coaching privately on the Westside. I keep sessions simple: one priority, high reps, honest feedback.",
            offersLessons: true, offersPaidHits: false,
            lessonRate: 5500, paidHitRate: nil,
            specialties: ["Technique", "Junior development", "Fitness"],
            beginnerFriendly: true, levelMin: 2.0, levelMax: 4.5, focus: "recreational",
            reviews: [], completed: 0, responseMinutes: nil, memberYearsAgo: 0)
        services[danielId] = [
            fixtureService(owner: danielId, type: .lesson, name: "Private lesson",
                           summary: "Fundamentals-first technical coaching",
                           details: "A focused hour on one part of your game. First session is diagnostic: we film, pick a priority, and set a four-week plan you can actually follow.",
                           duration: 60, durationMax: nil, price: 5500, starting: false,
                           levels: "2.0–4.5", fees: "Court fees not included.", sort: 0),
        ]
        reviews[danielId] = []
        windows[danielId] = []
        places[danielId] = [
            CoachPlace(coachId: danielId, courtId: UUID(), name: "Penmar Recreation Center", uses: 2),
        ]
    }

    // MARK: Priya — mixed reviews, one response

    private func buildPriya() {
        let priyaServices = [
            fixtureService(owner: priyaId, type: .lesson, name: "Private lesson",
                           summary: "Technique and point construction",
                           details: "Stroke mechanics and the patterns to use them in. I coach a compact, modern game built around consistency first.",
                           duration: 60, durationMax: nil, price: 7000, starting: false,
                           levels: "3.0–5.0", fees: "Court fees not included.", sort: 0),
            fixtureService(owner: priyaId, type: .paidHit, name: "Paid hitting session",
                           summary: "High-tempo practice sets",
                           details: "Practice sets and tie-breaks at full pace with a former tour-level hitter. Bring water.",
                           duration: 90, durationMax: nil, price: 5000, starting: false,
                           levels: "3.5–5.5", fees: "Court fees split.", sort: 1),
            fixtureService(owner: priyaId, type: .lesson, name: "Doubles clinic prep",
                           summary: "Positioning, poaching, and serve formations",
                           details: "A doubles-specific hour: where to stand, when to move, and the three formations every league team should run.",
                           duration: 60, durationMax: 90, price: 6000, starting: true,
                           levels: "3.0–4.5", fees: "Court fees not included.", sort: 2),
        ]
        var rows: [PublicReview] = []
        let curated: [(Int, String, [String], String?, String?)] = [
            (5, "Laura Chen", ["Knowledgeable", "Clear instruction"],
             "Priya rebuilt my volley grip in one session. Doubles partners have noticed.", nil),
            (5, "Mark Osei", ["Great hitting partner"],
             "Practice sets with someone who's played real tournaments — you can't get this from club mates.", nil),
            (5, "Jenny Duran", ["Personalized session", "Encouraging"],
             "She scouts your game fast and coaches to it. Loved the doubles hour.", nil),
            (5, "Steve Malone", ["Would book again"], nil, nil),
            (4, "Aisha Bakari", ["Knowledgeable"],
             "Great tennis mind. Sessions start a few minutes late sometimes, but the content is worth it.", nil),
            (4, "Rob Tierney", ["Good value"],
             "Strong fundamentals coaching. Would love a bit more written follow-up between sessions.", nil),
            (2, "Colin Vasquez", [],
             "Session was fine tennis-wise but ran twenty minutes short and the court fee situation wasn't what the listing said. Left frustrated.",
             "Colin — you're right about the timing and I refunded the difference the same evening. The court fee note is fixed on the listing. I'd welcome the chance to make it right."),
            (1, "Tamar Ellison", [], nil, nil),
        ]
        for (i, c) in curated.enumerated() {
            rows.append(fixtureReview(
                coach: priyaId, service: priyaServices[i % 3], rating: c.0, reviewer: c.1,
                tags: c.0 >= 4 ? c.2 : [], text: c.3, response: c.4,
                author: "Priya", monthsAgo: i / 2, index: 200 + i))
        }
        let genNames = ["Kate Brennan", "Hugo Martin", "Selin Aydin", "Pat Doyle",
                        "Yuki Mori", "Dan Feld", "Rosa Delgado", "Tim Nash",
                        "Anya Volkov", "Leo Grant", "Faye Osman", "Nick Serrano",
                        "Gabi Costa", "Sean Riley", "June Park"]
        for (i, name) in genNames.enumerated() {
            let rating = i < 10 ? 5 : (i < 13 ? 4 : 3)
            rows.append(fixtureReview(
                coach: priyaId, service: priyaServices[i % 2], rating: rating, reviewer: name,
                tags: rating >= 4 ? [["Clear instruction"], ["On time"], ["Knowledgeable"]][i % 3] : [],
                text: nil, response: nil, author: "Priya", monthsAgo: 1 + i / 3, index: 300 + i))
        }
        profiles[priyaId] = coachProfileRecord(
            id: priyaId, name: "Priya Shah", area: "West LA",
            bio: "Former ITF player, now coaching singles and doubles on the Westside. Direct feedback, structured sessions, and a soft spot for doubles tactics.",
            offersLessons: true, offersPaidHits: true,
            lessonRate: 7000, paidHitRate: 5000,
            specialties: ["Match strategy", "Technique", "Doubles"],
            beginnerFriendly: false, levelMin: 3.0, levelMax: 5.5, focus: "competitive",
            reviews: rows, completed: 58, responseMinutes: 190, memberYearsAgo: 1)
        services[priyaId] = priyaServices
        reviews[priyaId] = rows
        windows[priyaId] = [
            fixtureWindow(owner: priyaId, name: "Priya Shah", type: .lesson,
                          dayOffset: 2, startHour: 16, endHour: 19,
                          court: "Douglas Park Tennis Courts", price: 7000),
        ]
        places[priyaId] = [
            CoachPlace(coachId: priyaId, courtId: UUID(), name: "Douglas Park Tennis Courts", uses: 22),
            CoachPlace(coachId: priyaId, courtId: UUID(), name: "Memorial Park Tennis Courts", uses: 9),
        ]
    }

    // MARK: Own profile + blocked coach

    private func buildOwn() {
        profiles[ownId] = coachProfileRecord(
            id: ownId, name: "Marko Arboleda", area: "Santa Monica",
            bio: "Competitive baseliner offering structured paid hitting. Expect heavy topspin, honest pace, and drills with a scoreboard.",
            offersLessons: false, offersPaidHits: true,
            lessonRate: nil, paidHitRate: 4000,
            specialties: ["Consistency", "Fitness"],
            beginnerFriendly: true, levelMin: 3.0, levelMax: 4.5, focus: "recreational",
            reviews: [], completed: 9, responseMinutes: 35, memberYearsAgo: 1)
        let own = [
            fixtureService(owner: ownId, type: .paidHit, name: "Paid hitting session",
                           summary: "Structured practice with a competitive player",
                           details: "An hour of purposeful hitting: cross-court ladders, depth games, and first-to-seven point play to finish.",
                           duration: 60, durationMax: nil, price: 4000, starting: false,
                           levels: "3.0–4.5", fees: "Court fees split.", sort: 0),
        ]
        services[ownId] = own
        reviews[ownId] = []
        windows[ownId] = [
            fixtureWindow(owner: ownId, name: "Marko Arboleda", type: .paidHit,
                          dayOffset: 1, startHour: 18, endHour: 21,
                          court: "Reed Park Tennis Courts", price: 4000),
        ]
        places[ownId] = [
            CoachPlace(coachId: ownId, courtId: UUID(), name: "Reed Park Tennis Courts", uses: 6),
        ]
    }

    private func buildBlockedCoach() {
        profiles[blockedId] = coachProfileRecord(
            id: blockedId, name: "Jordan Blake", area: "Culver City",
            bio: "Club coach.", offersLessons: true, offersPaidHits: false,
            lessonRate: 6000, paidHitRate: nil,
            specialties: [], beginnerFriendly: true, levelMin: nil, levelMax: nil, focus: nil,
            reviews: [], completed: 12, responseMinutes: nil, memberYearsAgo: 1)
        services[blockedId] = []
        reviews[blockedId] = []
        windows[blockedId] = []
        places[blockedId] = []
    }

    // MARK: Builders

    private func coachProfileRecord(
        id: UUID, name: String, area: String, bio: String,
        offersLessons: Bool, offersPaidHits: Bool,
        lessonRate: Int?, paidHitRate: Int?,
        specialties: [String], beginnerFriendly: Bool,
        levelMin: Double?, levelMax: Double?, focus: String?,
        reviews: [PublicReview], completed: Int,
        responseMinutes: Int?, memberYearsAgo: Int
    ) -> CoachProfile {
        let dist = (1...5).map { star in reviews.filter { $0.rating == star }.count }
        let count = reviews.count
        let avg = count == 0 ? nil :
            (reviews.map(\.rating).reduce(0, +) as Int).asAverage(over: count)
        var tagUses: [String: Int] = [:]
        for r in reviews { for t in r.publicTags { tagUses[t, default: 0] += 1 } }
        let top = tagUses.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(4).map(\.key)
        return CoachProfile(
            id: id, displayName: name, avatarUrl: nil, homeAreaLabel: area,
            ntrp: 5.0, bio: bio,
            offersPaidHits: offersPaidHits, offersLessons: offersLessons,
            paidHitRateCents: paidHitRate, lessonRateCents: lessonRate,
            memberSince: Calendar.current.date(byAdding: .year, value: -memberYearsAgo, to: .now),
            specialties: specialties, beginnerFriendly: beginnerFriendly,
            levelMin: levelMin, levelMax: levelMax, focus: focus,
            reviewCount: count == 0 ? nil : count, avgRating: avg,
            star5: dist[4], star4: dist[3], star3: dist[2], star2: dist[1], star1: dist[0],
            topTags: top.isEmpty ? nil : Array(top),
            completedPaidSessions: completed,
            medianResponseMinutes: responseMinutes)
    }

    private func fixtureService(
        owner: UUID, type: ListingType, name: String, summary: String, details: String,
        duration: Int, durationMax: Int?, price: Int?, starting: Bool,
        levels: String, fees: String, sort: Int
    ) -> CoachService {
        CoachService(id: UUID(), ownerId: owner, listingType: type, name: name,
                     summary: summary, details: details, durationMin: duration,
                     durationMaxMin: durationMax, priceCents: price,
                     priceIsStarting: starting, levelsLabel: levels,
                     courtFeePolicy: fees, active: true, sortOrder: sort)
    }

    private func fixtureReview(
        coach: UUID, service: CoachService, rating: Int, reviewer: String,
        tags: [String], text: String?, response: String?, author: String,
        monthsAgo: Int, index: Int
    ) -> PublicReview {
        let cal = Calendar.current
        let published = cal.date(byAdding: .day, value: -(monthsAgo * 30 + index % 9), to: .now) ?? .now
        let monthDate = cal.date(byAdding: .month, value: -monthsAgo, to: .now) ?? .now
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-01"
        fmt.locale = Locale(identifier: "en_US_POSIX")
        let short = reviewer.split(separator: " ").count > 1
            ? "\(reviewer.split(separator: " ")[0]) \(reviewer.split(separator: " ")[1].prefix(1))."
            : reviewer
        return PublicReview(
            id: UUID(), coachId: coach, serviceType: service.listingType,
            serviceId: service.id, serviceName: service.name, rating: rating,
            publicTags: tags, writtenReview: text, publishedAt: published,
            sessionMonth: fmt.string(from: monthDate),
            reviewerName: short, reviewerAvatar: nil,
            responseId: response == nil ? nil : UUID(),
            responseBody: response,
            responsePublishedAt: response == nil ? nil : published.addingTimeInterval(86400))
    }

    private func fixtureWindow(
        owner: UUID, name: String, type: ListingType,
        dayOffset: Int, startHour: Int, endHour: Int,
        court: String?, price: Int
    ) -> CoachAvailabilityWindow {
        let cal = Calendar.current
        let day = cal.startOfDay(for: cal.date(byAdding: .day, value: dayOffset, to: .now) ?? .now)
        let start = cal.date(byAdding: .hour, value: startHour, to: day)!
        let end = cal.date(byAdding: .hour, value: endHour, to: day)!
        return CoachAvailabilityWindow(listing: MapListing(
            id: UUID(), ownerId: owner, ownerName: name, ownerNtrp: 5.0,
            type: type, windowStart: start, windowEnd: end, durationMin: 60,
            locationMode: court == nil ? .flexibleArea : .fixedCourt,
            courtId: court == nil ? nil : UUID(), courtName: court,
            areaRadiusM: court == nil ? 8000 : nil,
            levelMin: 2.5, levelMax: 5.5, priceCents: price,
            description: nil, displayLat: 34.0195, displayLng: -118.49))
    }

    private func daysUntilSaturday() -> Int {
        let weekday = Calendar.current.component(.weekday, from: .now)
        let delta = (7 - weekday + 7) % 7
        return delta == 0 ? 7 : delta
    }
}

private extension Int {
    /// Sum of ratings -> one-decimal average, matching the SQL round().
    func asAverage(over count: Int) -> Double {
        (Double(self) / Double(count) * 10).rounded() / 10
    }
}

// MARK: - Fixture repositories

struct FixtureCoachRepository: CoachRepository {
    let world: FixtureWorld

    private func pause() async { try? await Task.sleep(for: .milliseconds(280)) }

    func coachProfile(_ coachId: UUID) async throws -> CoachProfile? {
        await pause(); return world.profiles[coachId]
    }
    func services(_ coachId: UUID) async throws -> [CoachService] {
        await pause(); return world.services[coachId] ?? []
    }
    func availability(_ coachId: UUID) async throws -> [CoachAvailabilityWindow] {
        world.windows[coachId] ?? []
    }
    func places(_ coachId: UUID) async throws -> [CoachPlace] {
        world.places[coachId] ?? []
    }
    func hasCompletedSession(with coachId: UUID) async throws -> Bool {
        coachId == world.mayaId
    }
    func isBlocked(_ coachId: UUID) async throws -> Bool {
        world.blocked.contains(coachId)
    }
    func block(_ coachId: UUID) async throws {
        await pause(); world.blocked.insert(coachId)
    }
    func reportProfile(_ coachId: UUID, reason: String, note: String?) async throws {
        await pause()
    }
    func upsertService(_ draft: ServiceDraft) async throws {
        await pause()
        let service = CoachService(
            id: draft.id ?? UUID(), ownerId: world.ownId,
            listingType: draft.listingType, name: draft.name,
            summary: draft.summary.isEmpty ? nil : draft.summary,
            details: draft.details.isEmpty ? nil : draft.details,
            durationMin: draft.durationMin, durationMaxMin: draft.durationMaxMin,
            priceCents: draft.priceCents, priceIsStarting: draft.priceIsStarting,
            levelsLabel: draft.levelsLabel.isEmpty ? nil : draft.levelsLabel,
            courtFeePolicy: draft.courtFeePolicy.isEmpty ? nil : draft.courtFeePolicy,
            active: draft.active, sortOrder: draft.sortOrder)
        var list = world.services[world.ownId] ?? []
        if let i = list.firstIndex(where: { $0.id == service.id }) {
            list[i] = service
        } else {
            list.append(service)
        }
        world.services[world.ownId] = list
    }
}

struct FixtureReviewRepository: ReviewRepository {
    let world: FixtureWorld

    private func pause() async { try? await Task.sleep(for: .milliseconds(320)) }

    func eligibility(sessionId: UUID) async throws -> ReviewEligibility {
        await pause()
        let maya = world.profiles[world.mayaId]!
        func make(_ eligible: Bool, _ reason: String?) -> ReviewEligibility {
            ReviewEligibility(
                eligible: eligible, reason: reason, revieweeId: maya.id,
                revieweeName: maya.displayName, serviceType: .lesson,
                endsAt: Date.now.addingTimeInterval(-45 * 60),
                windowClosesAt: Date.now.addingTimeInterval(13.2 * 86400),
                existingReviewId: world.submittedReviews[sessionId]?.id)
        }
        if world.submittedReviews[sessionId] != nil { return make(false, "already_reviewed") }
        if world.outcomes[sessionId] == .didNotHappen { return make(false, "marked_not_happened") }
        switch sessionId {
        case world.cancelledSession: return make(false, "session_cancelled")
        case world.noShowSession: return make(false, "session_no_show")
        default: return make(true, nil)
        }
    }

    func prompts() async throws -> [ReviewPrompt] {
        [ReviewPrompt(sessionId: world.eligibleSession, serviceType: .lesson,
                      endedAt: .now.addingTimeInterval(-45 * 60),
                      windowClosesAt: .now.addingTimeInterval(13.2 * 86400),
                      coachId: world.mayaId, coachName: "Maya Rodriguez",
                      outcomeRecorded: world.outcomes[world.eligibleSession] != nil,
                      outcome: world.outcomes[world.eligibleSession],
                      reviewSubmitted: world.submittedReviews[world.eligibleSession] != nil,
                      reviewStatus: world.submittedReviews[world.eligibleSession]?.status)]
    }

    func coachReviews(coachId: UUID, serviceType: ListingType?, sort: ReviewSort,
                      offset: Int, limit: Int) async throws -> [PublicReview] {
        await pause()
        var rows = world.reviews[coachId] ?? []
        if let serviceType { rows = rows.filter { $0.serviceType == serviceType } }
        rows.sort { a, b in
            switch sort {
            case .mostRecent: (a.publishedAt ?? .distantPast) > (b.publishedAt ?? .distantPast)
            case .highestRated: a.rating == b.rating
                ? (a.publishedAt ?? .distantPast) > (b.publishedAt ?? .distantPast)
                : a.rating > b.rating
            case .lowestRated: a.rating == b.rating
                ? (a.publishedAt ?? .distantPast) > (b.publishedAt ?? .distantPast)
                : a.rating < b.rating
            }
        }
        guard offset < rows.count else { return [] }
        return Array(rows[offset..<min(offset + limit, rows.count)])
    }

    func submitOutcome(sessionId: UUID, outcome: OutcomeKind,
                       structuredReason: String?, privateNote: String?) async throws {
        await pause()
        world.outcomes[sessionId] = outcome
    }

    func submitReview(sessionId: UUID, rating: Int, publicTags: [String],
                      privateTags: [String], written: String?,
                      wouldBookAgain: WouldBookAgain) async throws -> MyReview {
        await pause()
        if let remaining = world.failuresRemaining[sessionId], remaining > 0 {
            world.failuresRemaining[sessionId] = remaining - 1
            throw URLError(.notConnectedToInternet)
        }
        let held = sessionId == world.moderationSession
        let review = MyReview(
            id: UUID(), sessionId: sessionId, rating: rating,
            status: held ? .pendingModeration : .published,
            submittedAt: .now, publishedAt: held ? nil : .now)
        world.submittedReviews[sessionId] = review
        if !held {
            // Live worlds update aggregates transactionally; the fixture
            // mirrors that so a fresh review shows up on Maya's page.
            let service = world.services[world.mayaId]?.first
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyy-MM-01"
            fmt.locale = Locale(identifier: "en_US_POSIX")
            let row = PublicReview(
                id: review.id, coachId: world.mayaId,
                serviceType: service?.listingType ?? .lesson,
                serviceId: service?.id, serviceName: service?.name,
                rating: rating, publicTags: rating >= 4 ? publicTags : [],
                writtenReview: written, publishedAt: .now,
                sessionMonth: fmt.string(from: .now),
                reviewerName: "You", reviewerAvatar: nil,
                responseId: nil, responseBody: nil, responsePublishedAt: nil)
            world.reviews[world.mayaId, default: []].insert(row, at: 0)
        }
        return review
    }

    func myReview(sessionId: UUID) async throws -> MyReview? {
        world.submittedReviews[sessionId]
    }

    func reportNoShow(sessionId: UUID) async throws {
        await pause()
        world.reportedNoShows.insert(sessionId)
    }

    func submitCoachResponse(reviewId: UUID, body: String) async throws {
        await pause()
        setResponse(reviewId: reviewId, body: body)
    }

    func updateCoachResponse(responseId: UUID, body: String) async throws {
        await pause()
        for rows in world.reviews.values {
            if let review = rows.first(where: { $0.responseId == responseId }) {
                setResponse(reviewId: review.id, body: body)
                return
            }
        }
    }

    func deleteCoachResponse(responseId: UUID) async throws {
        await pause()
        for rows in world.reviews.values {
            if let review = rows.first(where: { $0.responseId == responseId }) {
                setResponse(reviewId: review.id, body: nil)
                return
            }
        }
    }

    private func setResponse(reviewId: UUID, body: String?) {
        for (coach, rows) in world.reviews {
            guard let i = rows.firstIndex(where: { $0.id == reviewId }) else { continue }
            let r = rows[i]
            world.reviews[coach]?[i] = PublicReview(
                id: r.id, coachId: r.coachId, serviceType: r.serviceType,
                serviceId: r.serviceId, serviceName: r.serviceName, rating: r.rating,
                publicTags: r.publicTags, writtenReview: r.writtenReview,
                publishedAt: r.publishedAt, sessionMonth: r.sessionMonth,
                reviewerName: r.reviewerName, reviewerAvatar: r.reviewerAvatar,
                responseId: body == nil ? nil : UUID(),
                responseBody: body,
                responsePublishedAt: body == nil ? nil : .now)
        }
    }

    func reportReview(reviewId: UUID, reason: String, note: String?) async throws {
        await pause()
    }
}
