import SwiftUI

@main
struct CourtsideApp: App {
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
        if ProcessInfo.processInfo.environment["PROBE"] == "1" {
            ProbeView()
        } else {
            appBody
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
            } else {
                HomeView()
                    .tint(Theme.accent)
            }
        }
    }
}
