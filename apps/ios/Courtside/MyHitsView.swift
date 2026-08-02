import SwiftUI

/// My Hits list. `embedded: true` renders panel-style (no NavigationStack,
/// transparent list background) for use inside the HomeView bottom panel.
struct MyHitsContent: View {
    @Environment(AppState.self) private var app
    @Environment(\.panelExpanded) private var panelExpanded
    var embedded = false
    var onCreate: (() -> Void)? = nil
    var onSearch: (() -> Void)? = nil

    @State private var requests: [MyRequest] = []
    @State private var hits: [MyHit] = []
    @State private var counterTarget: MyRequest?
    @State private var error: String?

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
                Text("Your Schedule")
                    .font(.title2.bold())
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
                           onComplete: { act { try await Api.completeSession(hit.id) } },
                           onCancel: { act { try await Api.cancelSession(hit.id) } })
                }
            }
        }
    }

    /// Empty schedule: make your next move — a knotted line whose two
    /// arrowed tails sweep down toward the bar's Create and Search buttons.
    private var emptyState: some View {
        VStack(spacing: 4) {
            Spacer().frame(height: 22)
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
            TieShape()
                .stroke(Color(.tertiaryLabel),
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 6)
                .padding(.bottom, 92)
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
    }
}

/// A knot (circle) with two curved tails sweeping down, ending in
/// arrowheads aimed at the tab bar's Create item and Search circle.
struct TieShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let cx = rect.midX
        let top: CGFloat = 6
        let leftX = rect.width * 0.41   // ~ bar Create item
        let rightX = rect.width * 0.87  // ~ bar Search circle
        let endY = rect.maxY

        p.addEllipse(in: CGRect(x: cx - 6, y: top, width: 12, height: 12))

        p.move(to: CGPoint(x: cx - 5, y: top + 13))
        p.addCurve(
            to: CGPoint(x: leftX, y: endY),
            control1: CGPoint(x: cx - 64, y: top + 44),
            control2: CGPoint(x: leftX, y: endY - 46)
        )
        p.move(to: CGPoint(x: cx + 5, y: top + 13))
        p.addCurve(
            to: CGPoint(x: rightX, y: endY),
            control1: CGPoint(x: cx + 64, y: top + 44),
            control2: CGPoint(x: rightX, y: endY - 46)
        )

        for x in [leftX, rightX] {
            p.move(to: CGPoint(x: x - 5, y: endY - 7))
            p.addLine(to: CGPoint(x: x, y: endY))
            p.addLine(to: CGPoint(x: x + 5, y: endY - 7))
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
                    .foregroundStyle(request.isIncoming ? Theme.accent : .blue)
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
    let onComplete: () -> Void
    let onCancel: () -> Void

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

            if hit.status == .confirmed {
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
