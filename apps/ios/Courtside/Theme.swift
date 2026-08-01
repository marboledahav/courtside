import SwiftUI

enum Theme {
    /// Court green.
    static let accent = Color(red: 0.13, green: 0.55, blue: 0.36)
    static let clay = Color(red: 0.80, green: 0.42, blue: 0.25)

    static func tint(for type: ListingType) -> Color {
        switch type {
        case .freeHit: accent
        case .paidHit: .blue
        case .lesson: .purple
        }
    }
}

struct TypeBadge: View {
    let type: ListingType
    var body: some View {
        Label(type.label, systemImage: type.icon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Theme.tint(for: type).opacity(0.15), in: Capsule())
            .foregroundStyle(Theme.tint(for: type))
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
