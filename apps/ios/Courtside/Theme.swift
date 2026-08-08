import SwiftUI

// ============================================================
// Droma palette. Same five colors as the marketing site:
// white, near-black, cool gray, deep forest, signal green.
// Nothing warm, nothing off-family — if a color isn't forest,
// gray, or green, it doesn't belong in the app.
// ============================================================

enum Theme {
    /// #0E2A1F — the brand environment. Solid fills, brand surfaces,
    /// map venue markers, anything that should feel like Droma itself.
    static let forest = Color(red: 0.055, green: 0.165, blue: 0.122)
    /// #081C14 — the darkest tone, for gradient floors.
    static let forestDeep = Color(red: 0.031, green: 0.110, blue: 0.078)
    /// #22C55E — live, available, confirmed. Used sparingly and never
    /// as body text on white.
    static let signal = Color(red: 0.133, green: 0.773, blue: 0.369)
    /// #157F3D — the readable green: tints, links, small labels on
    /// white where signal green would be too light to pass contrast.
    static let accent = Color(red: 0.082, green: 0.498, blue: 0.239)
    /// #0A0A0A — near-black, for the paid/expertise family.
    static let ink = Color(red: 0.039, green: 0.039, blue: 0.039)

    static var forestGradient: LinearGradient {
        LinearGradient(colors: [forest, forestDeep],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Listing families stay inside the palette: free activity is
    /// signal green, paid play is forest, expertise is near-black.
    static func tint(for type: ListingType) -> Color {
        switch type {
        case .freeHit: signal
        case .paidHit: forest
        case .lesson: ink
        }
    }

    /// Type color that stays legible as text/iconography on white.
    static func inkTint(for type: ListingType) -> Color {
        switch type {
        case .freeHit: accent
        case .paidHit: forest
        case .lesson: ink
        }
    }
}

struct TypeBadge: View {
    let type: ListingType
    var body: some View {
        Label(type.label, systemImage: type.icon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Theme.inkTint(for: type).opacity(0.12), in: Capsule())
            .foregroundStyle(Theme.inkTint(for: type))
    }
}

struct StatusBadge: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

/// Forest-filled avatar used across the dashboard: initial in white on
/// the brand green, so people read as people and not as UI chrome.
struct InitialAvatar: View {
    let name: String
    var size: CGFloat = 44
    /// Coaches and paid providers read in near-black, matching the
    /// expertise family on the map.
    var expertise = false

    var body: some View {
        Circle()
            .fill(expertise ? Theme.ink : Theme.forest)
            .frame(width: size, height: size)
            .overlay(
                Text(String(name.prefix(1)).uppercased())
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(.white)
            )
    }
}
