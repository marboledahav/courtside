import SwiftUI

/// My Hits list. `embedded: true` renders panel-style (no NavigationStack,
/// transparent list background) for use inside the HomeView bottom panel.
struct MyHitsContent: View {
    @Environment(AppState.self) private var app
    @Environment(\.panelExpanded) private var panelExpanded
    @Environment(\.reviewRepository) private var reviewRepo
    var embedded = false
    var onCreate: (() -> Void)? = nil
    var onSearch: (() -> Void)? = nil

    @State private var requests: [MyRequest] = []
    @State private var hits: [MyHit] = []
    @State private var counterTarget: MyRequest?
    @State private var error: String?
    @State private var reviewPrompts: [UUID: ReviewPrompt] = [:]
    @State private var reviewTarget: ReviewPrompt?
    @State private var bookAgainCoach: UUID?

    private var today: [MyHit] {
        hits.filter { $0.status == .confirmed && Calendar.current.isDateInToday($0.startAt) }
    }
    private var upcoming: [MyHit] {
        hits.filter {
            $0.status == .confirmed
            && !Calendar.current.isDateInToday($0.startAt)
            && $0.startAt > .now
        }
    }
    private var past: [MyHit] {
        hits.filter { $0.status != .confirmed || $0.endAt < .now }
            .sorted { $0.startAt > $1.startAt }
    }

    private var isEmptyState: Bool { requests.isEmpty && hits.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if embedded {
                HStack(alignment: .center) {
                    Text("Your Schedule")
                        .font(.system(size: 27, weight: .bold))
                    Spacer()
                    ProfileAvatarMenu()
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
            }
            if embedded && isEmptyState {
                emptyState
            } else {
                scheduleList
            }
        }
        .task { await load() }
        .onChange(of: app.refreshTick) { Task { await load() } }
        .sheet(item: $counterTarget) { req in
            CounterSheet(request: req) { newStart in
                act { try await Api.counterRequest(req.id, start: newStart, courtId: nil) }
            }
            .presentationDetents([.height(340)])
        }
        .sheet(item: $reviewTarget) { prompt in
            PostSessionReviewFlow(sessionId: prompt.sessionId) {
                bookAgainCoach = prompt.coachId
            }
            .presentationDetents([.large])
        }
        .sheet(item: $bookAgainCoach) { coachId in
            CoachProfileView(coachId: coachId)
        }
        .alert("Something went wrong", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private var scheduleList: some View {
            List {
                if !requests.isEmpty {
                    Section("Requests") {
                        ForEach(requests) { req in
                            RequestRow(request: req,
                                       onAccept: { act { try await Api.acceptRequest(req.id) } },
                                       onDecline: {
                                           act {
                                               if req.isIncoming { try await Api.declineRequest(req.id) }
                                               else { try await Api.withdrawRequest(req.id) }
                                           }
                                       },
                                       onCounter: { counterTarget = req })
                        }
                    }
                }
                section("Today", today)
                section("Upcoming", upcoming)
                section("Past", past)

            }
            .scrollContentBackground(embedded ? .hidden : .visible)
            .contentMargins(.bottom, embedded ? 90 : 0, for: .scrollContent)
            .scrollDisabled(embedded && !panelExpanded)
            .refreshable { await load() }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [MyHit]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { hit in
                    HitRow(hit: hit,
                           reviewPrompt: reviewPrompts[hit.id],
                           onComplete: { act { try await Api.completeSession(hit.id) } },
                           onCancel: { act { try await Api.cancelSession(hit.id) } },
                           onReview: { reviewTarget = reviewPrompts[hit.id] })
                }
            }
        }
    }

    @Environment(\.paneOvershoot) private var paneOvershoot
    @Environment(\.paneUndershoot) private var paneUndershoot

    /// Empty schedule: make your next move.
    /// * Icon + copy parallax at half the card's rate, ending page-centered
    ///   when the card is pulled to full.
    /// * Two knotted, arrow-tipped lines pinned to the card BOTTOM (screen-
    ///   fixed while dragging), pointing at the bar's Create and Search —
    ///   and they poof away once the card reaches full.
    private var emptyState: some View {
        ZStack {
            VStack(spacing: 4) {
                Spacer().frame(height: 22 + paneOvershoot * 0.5)
                Image(systemName: "figure.run")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(Color(.secondaryLabel))
                    .padding(.bottom, 4)
                Text("Make your next move")
                    .font(.title3.weight(.semibold))
                Text("Search nearby activity or create one around your availability")
                    .font(.subheadline)
                    .foregroundStyle(Color(.secondaryLabel))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                Spacer()
            }

            VStack {
                Spacer()
                TieShape()
                    .stroke(Color(.systemGray4),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .frame(height: 88)
                    .padding(.bottom, 96)
                    .opacity(panelExpanded ? 0 : Double(max(0, 1 - paneUndershoot / 90)))
                    .scaleEffect(panelExpanded ? 0.8 : 1)
                    .animation(.easeOut(duration: 0.22), value: panelExpanded)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func act(_ op: @escaping () async throws -> Void) {
        Task {
            do {
                try await op()
                app.didWrite()
                await load()
            } catch {
                self.error = friendlyError(error)
            }
        }
    }

    private func load() async {
        do {
            async let r = Api.myRequests()
            async let h = Api.myHits()
            requests = try await r
            hits = try await h
        } catch {
            self.error = friendlyError(error)
        }
        // Review prompts are additive — a failure here never blocks
        // the schedule itself.
        if let prompts = try? await reviewRepo.prompts() {
            reviewPrompts = Dictionary(uniqueKeysWithValues: prompts.map { ($0.sessionId, $0) })
        }
    }
}

/// Two independent curvy lines, each tied with a small loop-knot along
/// its length, ending in arrowheads aimed at the tab bar's Create item
/// and Search circle. Distinct starting points, no origin circle.
struct TieShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width
        let h = rect.height
        let endY = rect.maxY
        let leftEnd = CGPoint(x: w * 0.41, y: endY)    // ~ bar Create
        let rightEnd = CGPoint(x: w * 0.87, y: endY)   // ~ bar Search

        // Line A -> Create: starts left of center, knot mid-way.
        let aStart = CGPoint(x: rect.midX - 30, y: 4)
        let aKnot = CGPoint(x: w * 0.43, y: h * 0.45)
        p.move(to: aStart)
        p.addQuadCurve(to: aKnot,
                       control: CGPoint(x: rect.midX - 66, y: h * 0.20))
        p.addArc(center: CGPoint(x: aKnot.x, y: aKnot.y + 8), radius: 8,
                 startAngle: .degrees(-90), endAngle: .degrees(270), clockwise: false)
        p.addQuadCurve(to: leftEnd,
                       control: CGPoint(x: leftEnd.x - 8, y: h * 0.78))

        // Line B -> Search: starts right of center, a touch lower.
        let bStart = CGPoint(x: rect.midX + 18, y: 14)
        let bKnot = CGPoint(x: w * 0.68, y: h * 0.40)
        p.move(to: bStart)
        p.addQuadCurve(to: bKnot,
                       control: CGPoint(x: rect.midX + 46, y: h * 0.12))
        p.addArc(center: CGPoint(x: bKnot.x, y: bKnot.y + 8), radius: 8,
                 startAngle: .degrees(-90), endAngle: .degrees(270), clockwise: false)
        p.addQuadCurve(to: rightEnd,
                       control: CGPoint(x: rightEnd.x + 5, y: h * 0.75))

        for end in [leftEnd, rightEnd] {
            p.move(to: CGPoint(x: end.x - 6, y: endY - 8))
            p.addLine(to: end)
            p.addLine(to: CGPoint(x: end.x + 6, y: endY - 8))
        }
        return p
    }
}

// MARK: - Rows

struct RequestRow: View {
    let request: MyRequest
    let onAccept: () -> Void
    let onDecline: () -> Void
    let onCounter: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: request.isIncoming
                      ? "arrow.down.left.circle.fill" : "arrow.up.right.circle.fill")
                    .foregroundStyle(request.isIncoming ? Theme.accent : Theme.forest)
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.otherName).font(.subheadline.weight(.semibold))
                    HStack(spacing: 6) {
                        TypeBadge(type: request.listingType)
                        if let ntrp = request.otherNtrp {
                            Text("NTRP \(ntrp.asNtrp)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                StatusBadge(text: request.isMyTurn ? "Your turn" : "Their turn",
                            color: request.isMyTurn ? Theme.accent : .secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Label {
                    Text(request.proposedStart,
                         format: .dateTime.weekday(.wide).month().day().hour().minute())
                } icon: { Image(systemName: "clock") }
                if let court = request.proposedCourtName {
                    Label(court, systemImage: "mappin.and.ellipse")
                }
                if let msg = request.message {
                    Label(msg, systemImage: "text.bubble").foregroundStyle(.secondary)
                }
            }
            .font(.caption)

            if request.isMyTurn {
                HStack {
                    Button("Accept", action: onAccept)
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                    Button("Counter", action: onCounter)
                        .buttonStyle(.bordered)
                    Button(request.isIncoming ? "Decline" : "Withdraw",
                           role: .destructive, action: onDecline)
                        .buttonStyle(.bordered)
                }
                .font(.footnote.weight(.semibold))
            } else {
                Button(request.isIncoming ? "Decline" : "Withdraw request",
                       role: .destructive, action: onDecline)
                    .buttonStyle(.borderless)
                    .font(.footnote)
            }
        }
        .padding(.vertical, 4)
    }
}

struct HitRow: View {
    let hit: MyHit
    var reviewPrompt: ReviewPrompt? = nil
    let onComplete: () -> Void
    let onCancel: () -> Void
    var onReview: (() -> Void)? = nil

    /// The review CTA replaces "Mark completed" for ended provider
    /// sessions — the outcome step confirms what happened first and
    /// completes the session as a side effect.
    private var showReviewCTA: Bool {
        guard let p = reviewPrompt, onReview != nil else { return false }
        return !p.reviewSubmitted && p.windowOpen
            && p.outcome != .didNotHappen && p.outcome != .needsHelp
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TypeBadge(type: hit.type)
                Text(hit.otherName).font(.subheadline.weight(.semibold))
                Spacer()
                statusBadge
            }
            HStack(spacing: 12) {
                Label {
                    Text(hit.startAt, format: .dateTime.weekday().month().day().hour().minute())
                } icon: { Image(systemName: "clock") }
                Label(hit.courtName, systemImage: "mappin.and.ellipse")
                    .lineLimit(1)
                if let p = hit.priceCents {
                    Text(p.asPrice).bold()
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if showReviewCTA {
                VStack(alignment: .leading, spacing: 6) {
                    if hit.status == .confirmed {
                        Text("How did it go? Tell us what happened before leaving a review.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button(hit.status == .confirmed ? "Review session" : "Review coach") {
                        onReview?()
                    }
                    .buttonStyle(.borderedProminent).tint(Theme.accent)
                    .font(.footnote.weight(.semibold))
                }
                .padding(.top, 2)
            } else if let p = reviewPrompt, p.reviewSubmitted {
                Label(p.reviewStatus == .pendingModeration
                      ? "Review submitted — it will appear after a quick review"
                      : "Reviewed",
                      systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.accent)
            } else if let p = reviewPrompt, !p.windowOpen, !p.reviewSubmitted {
                Text("Review period ended")
                    .font(.caption)
                    .foregroundStyle(Color(.tertiaryLabel))
            } else if hit.status == .confirmed {
                if hit.startAt <= .now {
                    Button("Mark completed", action: onComplete)
                        .buttonStyle(.borderedProminent).tint(Theme.accent)
                        .font(.footnote.weight(.semibold))
                } else {
                    Button("Cancel session", role: .destructive, action: onCancel)
                        .buttonStyle(.borderless)
                        .font(.footnote)
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch hit.status {
        case .confirmed: StatusBadge(text: "Confirmed", color: Theme.accent)
        case .completed: StatusBadge(text: "Completed", color: .secondary)
        case .cancelled: StatusBadge(text: "Cancelled", color: .red)
        case .noShow: StatusBadge(text: "No-show", color: .orange)
        }
    }
}

// MARK: - Counter-offer sheet

struct CounterSheet: View {
    @Environment(\.dismiss) private var dismiss
    let request: MyRequest
    let onSubmit: (Date) -> Void

    @State private var newStart: Date

    init(request: MyRequest, onSubmit: @escaping (Date) -> Void) {
        self.request = request
        self.onSubmit = onSubmit
        _newStart = State(initialValue: request.proposedStart)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Suggest a different time — \(request.otherName) can accept or counter back. No back-and-forth chat needed.")
                        .font(.footnote).foregroundStyle(.secondary)
                    DatePicker("New start", selection: $newStart,
                               in: request.windowStart...request.windowEnd,
                               displayedComponents: [.date, .hourAndMinute])
                }
                Section {
                    Button {
                        onSubmit(newStart)
                        dismiss()
                    } label: {
                        HStack { Spacer(); Text("Send counter-offer").bold(); Spacer() }
                    }
                }
            }
            .navigationTitle("Counter-offer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
            }
        }
        .tint(Theme.accent)
    }
}
