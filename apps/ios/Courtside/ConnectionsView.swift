import SwiftUI

struct ConnectionsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var connections: [Connection] = []
    @State private var rebookType: ListingType?
    @State private var courts: [Court] = []
    @State private var error: String?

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
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Circle()
                                    .fill(Theme.accent.opacity(0.15))
                                    .frame(width: 40, height: 40)
                                    .overlay(
                                        Text(String(c.displayName.prefix(1)))
                                            .font(.headline)
                                            .foregroundStyle(Theme.accent)
                                    )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.displayName).font(.subheadline.weight(.semibold))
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
                            }
                            Button {
                                rebookType = c.sessionTypes.first ?? .freeHit
                            } label: {
                                Label("Hit again", systemImage: "arrow.clockwise.circle.fill")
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
