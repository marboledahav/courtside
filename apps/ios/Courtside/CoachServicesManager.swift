import SwiftUI

// ============================================================
// "Manage services" on the provider's own profile: the durable
// service rows shown to clients (name, duration, price framing).
// Writes go through the upsert_service RPC via the repository.
// ============================================================

struct CoachServicesManager: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.coachRepository) private var coachRepo
    @Environment(AppState.self) private var app

    @Binding var services: [CoachService]
    @State private var editing: ServiceDraft?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if services.isEmpty {
                    ContentUnavailableView {
                        Label("No services yet", systemImage: "graduationcap")
                    } description: {
                        Text("Add what clients can book — a lesson, a paid hitting session, match coaching.")
                    }
                }
                ForEach(services) { service in
                    Button {
                        editing = ServiceDraft(service)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(service.name)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Color(.label))
                                Text("\(service.durationLabel) · \(service.priceLabel)\(service.active ? "" : " · Hidden")")
                                    .font(.subheadline)
                                    .foregroundStyle(Color(.secondaryLabel))
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color(.tertiaryLabel))
                        }
                    }
                }
                Section {
                    Button {
                        var draft = ServiceDraft()
                        draft.sortOrder = (services.map(\.sortOrder).max() ?? -1) + 1
                        editing = draft
                    } label: {
                        Label("Add a service", systemImage: "plus")
                            .font(.body.weight(.semibold))
                    }
                    .tint(Theme.accent)
                }
            }
            .navigationTitle("Services")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Couldn't save", isPresented: .constant(error != nil)) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
        }
        .tint(Theme.accent)
        .sheet(item: $editing) { draft in
            ServiceEditorSheet(draft: draft) { saved in
                Task {
                    do {
                        try await coachRepo.upsertService(saved)
                        if let me = app.profile?.id {
                            services = try await coachRepo.services(me)
                        }
                        app.didWrite()
                    } catch {
                        self.error = friendlyReviewError(error)
                    }
                }
            }
        }
    }
}

// `id: UUID?` — Optional is Hashable, which is all Identifiable needs;
// a new draft (nil id) is one identity, which is correct for the sheet.
extension ServiceDraft: Identifiable {}

struct ServiceEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: ServiceDraft
    let onSave: (ServiceDraft) -> Void

    private let durations = [30, 45, 60, 90, 120]

    var body: some View {
        NavigationStack {
            Form {
                Section("What is it?") {
                    TextField("Service name (e.g. Private lesson)", text: $draft.name)
                    Picker("Type", selection: $draft.listingType) {
                        Text("Lesson").tag(ListingType.lesson)
                        Text("Paid hitting").tag(ListingType.paidHit)
                    }
                    TextField("One-line summary", text: $draft.summary, axis: .vertical)
                        .lineLimit(1...2)
                    TextField("Full description", text: $draft.details, axis: .vertical)
                        .lineLimit(3...6)
                }
                Section("Session") {
                    Picker("Duration", selection: $draft.durationMin) {
                        ForEach(durations, id: \.self) { Text("\($0) min").tag($0) }
                    }
                    HStack {
                        Text("Price")
                        Spacer()
                        Text("$")
                        TextField("65", text: Binding(
                            get: { draft.priceCents.map { String($0 / 100) } ?? "" },
                            set: { draft.priceCents = Int($0).map { $0 * 100 } }
                        ))
                        .keyboardType(.numberPad)
                        .frame(width: 64)
                        .multilineTextAlignment(.trailing)
                    }
                    Toggle("Show as starting price", isOn: $draft.priceIsStarting)
                    TextField("Player levels (e.g. 3.0–4.5)", text: $draft.levelsLabel)
                    TextField("Court fee policy", text: $draft.courtFeePolicy, axis: .vertical)
                        .lineLimit(1...3)
                }
                Section {
                    Toggle("Visible to players", isOn: $draft.active)
                }
                Section {
                    Button {
                        onSave(draft)
                        dismiss()
                    } label: {
                        HStack { Spacer(); Text("Save service").bold(); Spacer() }
                    }
                    .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .navigationTitle(draft.id == nil ? "New service" : "Edit service")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(Theme.accent)
    }
}
