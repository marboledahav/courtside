import SwiftUI

struct ProfileView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var draft: Profile?
    @State private var saved = false
    @State private var error: String?

    private let levels = stride(from: 1.0, through: 7.0, by: 0.5).map { $0 }

    var body: some View {
        NavigationStack {
            Form {
                if let p = Binding($draft) {
                    Section("About you") {
                        TextField("Name", text: p.displayName)
                        TextField("Playing background", text: bind(p.bio), axis: .vertical)
                            .lineLimit(2...4)
                        Picker("NTRP level", selection: bind(p.ntrp, 3.5)) {
                            ForEach(levels, id: \.self) { Text($0.asNtrp).tag($0) }
                        }
                    }

                    Section {
                        TextField("Area (e.g. Santa Monica)", text: bind(p.homeAreaLabel))
                        VStack(alignment: .leading) {
                            Text("Travel radius: \(p.travelRadiusM.wrappedValue / 1000) km")
                                .font(.subheadline)
                            Slider(
                                value: Binding(
                                    get: { Double(p.travelRadiusM.wrappedValue) },
                                    set: { p.travelRadiusM.wrappedValue = Int($0) }
                                ),
                                in: 1000...30000, step: 1000
                            )
                        }
                    } header: {
                        Text("Home area")
                    } footer: {
                        Text("Your exact location is never shown to anyone.")
                    }

                    Section("Services") {
                        Toggle("Looking for free hits", isOn: p.lookingForFreeHits)
                        Toggle("Offer free hits", isOn: p.offersFreeHits)
                        Toggle("Offer paid hits", isOn: p.offersPaidHits)
                        if p.offersPaidHits.wrappedValue {
                            rateField("Paid hit rate", cents: p.paidHitRateCents)
                        }
                        Toggle("Offer lessons", isOn: p.offersLessons)
                        if p.offersLessons.wrappedValue {
                            rateField("Lesson rate", cents: p.lessonRateCents)
                        }
                    }

                    if let error {
                        Section { Text(error).foregroundStyle(.red).font(.footnote) }
                    }

                    Section {
                        Button(action: save) {
                            HStack {
                                Spacer()
                                Text(saved ? "Saved ✓" : "Save changes").bold()
                                Spacer()
                            }
                        }
                    }
                }

                Section {
                    LabeledContent("Signed in as") {
                        Text(app.session?.user.email ?? "—")
                    }
                    Button("Sign out", role: .destructive) {
                        Task { await app.signOut() }
                    }
                }
            }
            .navigationTitle("Profile")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.accent)
        .task {
            if let p = app.profile {
                draft = p
            } else {
                draft = try? await Api.myProfile()
            }
        }
    }

    private func bind(_ b: Binding<String?>, _ fallback: String = "") -> Binding<String> {
        Binding(get: { b.wrappedValue ?? fallback }, set: { b.wrappedValue = $0 })
    }

    private func bind(_ b: Binding<Double?>, _ fallback: Double) -> Binding<Double> {
        Binding(get: { b.wrappedValue ?? fallback }, set: { b.wrappedValue = $0 })
    }

    private func rateField(_ label: String, cents: Binding<Int?>) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text("$")
            TextField("40", text: Binding(
                get: { cents.wrappedValue.map { String($0 / 100) } ?? "" },
                set: { cents.wrappedValue = Int($0).map { $0 * 100 } }
            ))
            .keyboardType(.numberPad)
            .frame(width: 60)
            .multilineTextAlignment(.trailing)
            Text("/ hr").foregroundStyle(.secondary)
        }
    }

    private func save() {
        guard let draft else { return }
        error = nil
        Task {
            do {
                try await Api.updateProfile(draft)
                app.profile = draft
                saved = true
                try? await Task.sleep(for: .seconds(2))
                saved = false
            } catch {
                self.error = friendlyError(error)
            }
        }
    }
}
