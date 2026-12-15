import SwiftUI

enum CockpitTheme {
    static let background = Color(red: 0.043, green: 0.059, blue: 0.098)     // #0B0F19
    static let surface = Color(red: 0.082, green: 0.110, blue: 0.180)        // #151C2E
    static let surfaceElevated = Color(red: 0.114, green: 0.153, blue: 0.243) // #1D273E
    static let border = Color.white.opacity(0.10)
    static let accentCyan = Color(red: 0.16, green: 0.74, blue: 0.98)
    static let accentGreen = Color(red: 0.16, green: 0.84, blue: 0.56)
    static let accentAmber = Color(red: 0.99, green: 0.72, blue: 0.18)
    static let accentRed = Color(red: 0.96, green: 0.28, blue: 0.36)
    static let textPrimary = Color.white
    static let textSecondary = Color(red: 0.65, green: 0.72, blue: 0.82)
}

struct CockpitCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 16
    var padding: CGFloat = 12

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(CockpitTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(CockpitTheme.border, lineWidth: 1)
            )
    }
}

extension View {
    func cockpitCard(cornerRadius: CGFloat = 16, padding: CGFloat = 12) -> some View {
        modifier(CockpitCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}
