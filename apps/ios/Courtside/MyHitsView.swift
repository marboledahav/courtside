import SwiftUI

/// My Hits list. `embedded: true` renders panel-style (no NavigationStack,
/// transparent list background) for use inside the HomeView bottom panel.
struct MyHitsContent: View {
    @Environment(AppState.self) private var app
    @Environment(\.panelExpanded) private var panelExpanded
    var embedded = false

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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if embedded {
                Text("My Hits")
                    .font(.title3.bold())
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
            }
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

                if requests.isEmpty && hits.isEmpty {
                    ContentUnavailableView(
                        "No hits yet",
                        systemImage: "tennisball",
                        description: Text("Post availability or request a session from the map.")
                    )
                }
            }
            .scrollContentBackground(embedded ? .hidden : .visible)
            .contentMargins(.bottom, embedded ? 110 : 0, for: .scrollContent)
            .scrollDisabled(embedded && !panelExpanded)
            .refreshable { await load() }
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
