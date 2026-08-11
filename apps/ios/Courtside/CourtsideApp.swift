import SwiftUI

// The Xcode target, bundle id and source folder are still named
// Courtside — renaming those is a provisioning-profile migration, not
// a branding change. Everything the user sees says droma.
@main
struct DromaApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .task { await appState.watchAuth() }
        }
    }
}

struct RootView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        #if DEBUG
        if ProcessInfo.processInfo.environment["REVIEW_GALLERY"] == "1" {
            ReviewGalleryView()
        } else {
            switch ProcessInfo.processInfo.environment["PROBE"] {
            case "1": ProbeView()
            case "2": UIKitProbeView().ignoresSafeArea()
            default: appBody
            }
        }
        #else
        appBody
        #endif
    }

    private var appBody: some View {
        Group {
            if !app.bootstrapped {
                ProgressView()
            } else if app.session == nil {
                AuthView()
            } else if let profile = app.profile, showOnboarding(profile) {
                OnboardingView(profile: profile)
            } else {
                HomeView(initialCenter: app.profile?.areaCenter)
                    .tint(Theme.accent)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: app.profile?.onboardingComplete)
    }

    /// New accounts build their Droma before touching Explore. The local
    /// flag backstops the DB one so an offline completion never loops
    /// someone back into onboarding.
    private func showOnboarding(_ profile: Profile) -> Bool {
        if app.onboardingJustCompleted { return false }
        #if DEBUG
        switch ProcessInfo.processInfo.environment["ONBOARD"] {
        case "1": return true
        case "0": return false
        default: break
        }
        #endif
        return !profile.onboardingComplete
            && !OnboardingStore.isLocallyComplete(userId: profile.id)
    }
}
