#if DEBUG
import SwiftUI
import UIKit

/// PROBE=2 — the UIKit variant: does UISheetPresentationController
/// presented from a tab's view controller coexist with the iOS 26
/// tab bar (bar in front + tappable), as Flighty appears to do?
struct UIKitProbeView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UITabBarController {
        let tabs = UITabBarController()
        let a = UIViewController(); a.view.backgroundColor = .systemMint
        a.tabBarItem = UITabBarItem(title: "Explore", image: UIImage(systemName: "map.fill"), tag: 0)
        let b = UIViewController(); b.view.backgroundColor = .systemOrange
        b.tabBarItem = UITabBarItem(title: "My Hits", image: UIImage(systemName: "calendar"), tag: 1)
        let c = UIViewController(); c.view.backgroundColor = .systemIndigo
        c.tabBarItem = UITabBarItem(title: "Search", image: UIImage(systemName: "magnifyingglass"), tag: 2)
        tabs.viewControllers = [a, b, c]

        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let sheetVC = UIViewController()
            sheetVC.view.backgroundColor = .secondarySystemBackground
            let label = UILabel()
            label.text = "UIKit sheet"
            label.font = .boldSystemFont(ofSize: 28)
            label.translatesAutoresizingMaskIntoConstraints = false
            sheetVC.view.addSubview(label)
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: sheetVC.view.centerXAnchor),
                label.centerYAnchor.constraint(equalTo: sheetVC.view.centerYAnchor),
            ])
            if let sheet = sheetVC.sheetPresentationController {
                sheet.detents = [.custom { _ in 190 }, .medium(), .large()]
                sheet.largestUndimmedDetentIdentifier = .large
                sheet.prefersGrabberVisible = false
            }
            sheetVC.isModalInPresentation = true
            a.present(sheetVC, animated: true)
        }
        return tabs
    }

    func updateUIViewController(_ vc: UITabBarController, context: Context) {}
}

/// Launch with PROBE=1.
/// v1 finding: a sheet attached to the TabView ROOT presents at window
/// level, renders above the floating tab bar, and kills it.
/// v2 question (Marko's Flighty observation): does a sheet presented
/// from INSIDE a tab's content coexist with the bar — bar in front,
/// tappable, over-drag choreography?
struct ProbeView: View {
    @State private var tab = 0
    @State private var sheetUp = false

    var body: some View {
        TabView(selection: $tab) {
            Tab("Explore", systemImage: "map.fill", value: 0) {
                Color.mint
                    .ignoresSafeArea()
                    .sheet(isPresented: $sheetUp) {
                        VStack(spacing: 12) {
                            Text("In-tab sheet").font(.headline)
                            Text("tab = \(tab)").font(.largeTitle.bold())
                        }
                        .presentationDetents([.height(190), .medium, .large])
                        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                        .presentationDragIndicator(.hidden)
                        .interactiveDismissDisabled()
                    }
                    .task { sheetUp = true }
            }
            Tab("My Hits", systemImage: "calendar", value: 1) {
                Color.orange.ignoresSafeArea()
            }
            Tab("Search", systemImage: "magnifyingglass", value: 2, role: .search) {
                Color.indigo.ignoresSafeArea()
            }
        }
    }
}
#endif
