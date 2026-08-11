import SwiftUI

struct ConnectionsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var connections: [Connection] = []
    @State private var rebookType: ListingType?
    @State private var courts: [Court] = []
    @State private var error: String?
    @State private var coachProfile: UUID?

    var body: some View {
        NavigationStack {
            List {
                if connections.isEmpty {
                    ContentUnavailableView(
                        "No connections yet",
                        systemImage: "person.2",
                        description: Text("People you complete sessions with show up here — no followers, just real hits.")
                    )
                } else {
                    ForEach(connections) { c in
                        let isProvider = c.sessionTypes.contains(.lesson)
                            || c.sessionTypes.contains(.paidHit)
                        VStack(alignment: .leading, spacing: 6) {
                            // Providers get a public profile — the identity
                            // area opens it.
                            Button {
                                if isProvider { coachProfile = c.otherId }
                            } label: {
                                HStack {
                                    InitialAvatar(name: c.displayName, size: 40,
                                                  expertise: c.sessionTypes.contains(.lesson))
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(c.displayName).font(.subheadline.weight(.semibold))
                                            if c.sessionTypes.contains(.lesson) {
                                                Text("Coach")
                                                    .font(.caption2.weight(.bold))
                                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                                    .background(Theme.ink.opacity(0.08), in: Capsule())
                                            }
                                        }
                                        Text("\(c.completedSessions) session\(c.completedSessions == 1 ? "" : "s") · last \(c.lastSessionAt, format: .dateTime.month().day())")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if let ntrp = c.ntrp {
                                        Text(ntrp.asNtrp)
                                            .font(.caption.bold())
                                            .padding(6)
                                            .background(.quaternary, in: Circle())
                                    }
                                    if isProvider {
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color(.tertiaryLabel))
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Button {
                                if isProvider {
                                    coachProfile = c.otherId
                                } else {
                                    rebookType = c.sessionTypes.first ?? .freeHit
                                }
                            } label: {
                                Label(isProvider ? "Book again" : "Hit again",
                                      systemImage: "arrow.clockwise.circle.fill")
                                    .font(.footnote.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .tint(Theme.accent)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Connections")
            .refreshable { await load() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.accent)
        .task { await load() }
        .onChange(of: app.refreshTick) { Task { await load() } }
        .sheet(item: $rebookType) { type in
            CreateListingView(
                courts: courts,
                prefillCourt: nil,
                areaCenter: .init(latitude: 34.012, longitude: -118.472),
                prefillType: type
            )
        }
        .sheet(item: $coachProfile) { id in
            CoachProfileView(coachId: id)
        }
        .alert("Couldn't load", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func load() async {
        do {
            async let c = Api.connections()
            async let k = Api.courts()
            connections = try await c
            courts = try await k
        } catch {
            self.error = friendlyError(error)
        }
    }
}
