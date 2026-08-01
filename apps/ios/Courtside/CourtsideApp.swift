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
        Group {
            if !app.bootstrapped {
                ProgressView()
            } else if app.session == nil {
                AuthView()
            } else {
                MainTabView()
            }
        }
    }
}

struct MainTabView: View {
    @State private var selection: Int = {
        #if DEBUG
        Int(ProcessInfo.processInfo.environment["START_TAB"] ?? "0") ?? 0
        #else
        0
        #endif
    }()

    var body: some View {
        TabView(selection: $selection) {
            ExploreView()
                .tabItem { Label("Explore", systemImage: "map.fill") }
                .tag(0)
            MyHitsView()
                .tabItem { Label("My Hits", systemImage: "calendar") }
                .tag(1)
            ConnectionsView()
                .tabItem { Label("Connections", systemImage: "person.2.fill") }
                .tag(2)
            ProfileView()
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }
                .tag(3)
        }
        .tint(Theme.accent)
    }
}
