import SwiftUI
import Supabase

struct AuthView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var displayName = ""
    @State private var isSignUp = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 14) {
                        DromaMark(tint: .white)
                            .frame(width: 62, height: 62)
                            .padding(20)
                            .background(Theme.forestGradient,
                                        in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                            .shadow(color: Theme.forest.opacity(0.28), radius: 14, y: 6)
                        VStack(spacing: 4) {
                            Text("droma")
                                .font(.system(size: 34, weight: .medium, design: .rounded))
                                .kerning(-0.5)
                            Text("Find your next session.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }

                Section {
                    if isSignUp {
                        TextField("Name", text: $displayName)
                            .textContentType(.name)
                    }
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password)
                }

                if let error {
                    Section { Text(error).foregroundStyle(.red).font(.footnote) }
                }

                Section {
                    Button(action: submit) {
                        HStack {
                            Spacer()
                            if busy { ProgressView() } else {
                                Text(isSignUp ? "Create account" : "Sign in").bold()
                            }
                            Spacer()
                        }
                    }
                    .disabled(busy || email.isEmpty || password.isEmpty)

                    Button(isSignUp ? "I have an account" : "New here? Create an account") {
                        isSignUp.toggle()
                        error = nil
                    }
                    .font(.footnote)
                } footer: {
                    Text("One account for playing, booking, and offering sessions. Sign in with Apple arrives with the TestFlight build.")
                }

                #if DEBUG
                Section("Dev quick fill") {
                    HStack {
                        ForEach(["alice", "bob", "carol"], id: \.self) { name in
                            Button(name.capitalized) {
                                email = "\(name)@dev.local"
                                password = "password123"
                                isSignUp = false
                            }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
                #endif
            }
        }
        .tint(Theme.accent)
        #if DEBUG
        .task {
            // Headless dev/testing hook: SIMCTL_CHILD_AUTOLOGIN=alice
            if let who = ProcessInfo.processInfo.environment["AUTOLOGIN"] {
                email = "\(who)@dev.local"
                password = "password123"
                submit()
            }
        }
        #endif
    }

    private func submit() {
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                if isSignUp {
                    try await supa.auth.signUp(
                        email: email,
                        password: password,
                        data: ["display_name": .string(displayName.isEmpty ? email : displayName)]
                    )
                } else {
                    try await supa.auth.signIn(email: email, password: password)
                }
            } catch {
                self.error = friendlyError(error)
            }
        }
    }
}
