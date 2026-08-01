import Foundation
import Observation
import Supabase

@Observable
final class AppState {
    var session: Session?
    var profile: Profile?
    var bootstrapped = false

    /// Bumped after any successful write so open screens know to reload.
    var refreshTick = 0

    @MainActor
    func watchAuth() async {
        for await change in supa.auth.authStateChanges {
            session = change.session
            if change.session != nil {
                profile = try? await Api.myProfile()
            } else {
                profile = nil
            }
            bootstrapped = true
        }
    }

    @MainActor
    func didWrite() { refreshTick += 1 }

    func signOut() async {
        try? await supa.auth.signOut()
    }
}
