#if DEBUG
import SwiftUI

/// Launch with PROBE=1. Answers one question empirically:
/// on iOS 26, does the floating tab bar stay visible and tappable
/// while a detented, non-dismissable sheet is presented?
struct ProbeView: View {
    @State private var tab = 0
    @State private var sheetUp = true

    var body: some View {
        TabView(selection: $tab) {
            Tab("Explore", systemImage: "map.fill", value: 0) {
                Color.mint.ignoresSafeArea()
            }
            Tab("My Hits", systemImage: "calendar", value: 1) {
                Color.orange.ignoresSafeArea()
            }
            Tab("Search", systemImage: "magnifyingglass", value: 2, role: .search) {
                Color.indigo.ignoresSafeArea()
            }
        }
        .sheet(isPresented: $sheetUp) {
            VStack(spacing: 12) {
                Text("Dashboard probe").font(.headline)
                Text("selected tab = \(tab)").font(.largeTitle.bold())
            }
            .presentationDetents([.height(190), .medium, .large])
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            .interactiveDismissDisabled()
        }
    }
}
#endif
