import SwiftUI
import LinceCore

struct KeyboardThemePalette {
    let usesSystemGlassBackground: Bool
    let background: Color
    let keyBackground: Color
    let specialKeyBackground: Color
    let keyText: Color
    let hintText: Color
    let accent: Color
    let accentText: Color
    let candidateBarBackground: Color
    let drawerBackground: Color
    let keyShadow: Color

    static func resolve(theme: LinceThemeId, colorScheme: ColorScheme) -> KeyboardThemePalette {
        let isDark = (colorScheme == .dark)
        switch theme {
        case .systemMaterial:
            // Transparent root & top bar so iOS's native rounded Liquid Glass keyboard container shows through seamlessly.
            return isDark
                ? KeyboardThemePalette(
                    usesSystemGlassBackground: true,
                    background: .clear,
                    keyBackground: Color.white.opacity(0.22),
                    specialKeyBackground: Color.white.opacity(0.12),
                    keyText: .white,
                    hintText: Color.white.opacity(0.60),
                    accent: Color(red: 0.18, green: 0.68, blue: 0.50),
                    accentText: .white,
                    candidateBarBackground: .clear,
                    drawerBackground: Color(red: 0.14, green: 0.14, blue: 0.16).opacity(0.96),
                    keyShadow: Color.black.opacity(0.28)
                )
                : KeyboardThemePalette(
                    usesSystemGlassBackground: true,
                    background: .clear,
                    keyBackground: Color.white.opacity(0.92),
                    specialKeyBackground: Color.black.opacity(0.10),
                    keyText: .black,
                    hintText: Color.black.opacity(0.48),
                    accent: Color(red: 0.13, green: 0.55, blue: 0.40),
                    accentText: .white,
                    candidateBarBackground: .clear,
                    drawerBackground: Color(red: 0.92, green: 0.93, blue: 0.95).opacity(0.97),
                    keyShadow: Color.black.opacity(0.16)
                )
        case .linceForest:
            return isDark
                ? KeyboardThemePalette(
                    usesSystemGlassBackground: false,
                    background: Color(red: 0.08, green: 0.13, blue: 0.11),
                    keyBackground: Color(red: 0.16, green: 0.24, blue: 0.20),
                    specialKeyBackground: Color(red: 0.11, green: 0.18, blue: 0.15),
                    keyText: Color(red: 0.92, green: 0.97, blue: 0.94),
                    hintText: Color(red: 0.60, green: 0.78, blue: 0.70),
                    accent: Color(red: 0.24, green: 0.68, blue: 0.50),
                    accentText: .white,
                    candidateBarBackground: Color(red: 0.07, green: 0.11, blue: 0.09),
                    drawerBackground: Color(red: 0.08, green: 0.13, blue: 0.11),
                    keyShadow: Color.black.opacity(0.45)
                )
                : KeyboardThemePalette(
                    usesSystemGlassBackground: false,
                    background: Color(red: 0.88, green: 0.93, blue: 0.90),
                    keyBackground: Color(red: 0.98, green: 1.0, blue: 0.99),
                    specialKeyBackground: Color(red: 0.77, green: 0.86, blue: 0.81),
                    keyText: Color(red: 0.08, green: 0.18, blue: 0.14),
                    hintText: Color(red: 0.25, green: 0.45, blue: 0.36),
                    accent: Color(red: 0.13, green: 0.53, blue: 0.38),
                    accentText: .white,
                    candidateBarBackground: Color(red: 0.92, green: 0.96, blue: 0.94),
                    drawerBackground: Color(red: 0.88, green: 0.93, blue: 0.90),
                    keyShadow: Color(red: 0.08, green: 0.25, blue: 0.18).opacity(0.18)
                )
        case .warmApricot:
            return isDark
                ? KeyboardThemePalette(
                    usesSystemGlassBackground: false,
                    background: Color(red: 0.15, green: 0.11, blue: 0.09),
                    keyBackground: Color(red: 0.25, green: 0.19, blue: 0.15),
                    specialKeyBackground: Color(red: 0.19, green: 0.14, blue: 0.11),
                    keyText: Color(red: 0.99, green: 0.94, blue: 0.89),
                    hintText: Color(red: 0.82, green: 0.66, blue: 0.55),
                    accent: Color(red: 0.92, green: 0.54, blue: 0.24),
                    accentText: .white,
                    candidateBarBackground: Color(red: 0.12, green: 0.09, blue: 0.07),
                    drawerBackground: Color(red: 0.15, green: 0.11, blue: 0.09),
                    keyShadow: Color.black.opacity(0.45)
                )
                : KeyboardThemePalette(
                    usesSystemGlassBackground: false,
                    background: Color(red: 0.95, green: 0.89, blue: 0.84),
                    keyBackground: Color(red: 1.0, green: 0.98, blue: 0.96),
                    specialKeyBackground: Color(red: 0.88, green: 0.79, blue: 0.71),
                    keyText: Color(red: 0.22, green: 0.13, blue: 0.08),
                    hintText: Color(red: 0.55, green: 0.36, blue: 0.24),
                    accent: Color(red: 0.88, green: 0.48, blue: 0.18),
                    accentText: .white,
                    candidateBarBackground: Color(red: 0.97, green: 0.93, blue: 0.89),
                    drawerBackground: Color(red: 0.95, green: 0.89, blue: 0.84),
                    keyShadow: Color(red: 0.35, green: 0.18, blue: 0.06).opacity(0.16)
                )
        case .midnightInk:
            return KeyboardThemePalette(
                usesSystemGlassBackground: false,
                background: Color(red: 0.07, green: 0.08, blue: 0.10),
                keyBackground: Color(red: 0.16, green: 0.17, blue: 0.21),
                specialKeyBackground: Color(red: 0.11, green: 0.12, blue: 0.15),
                keyText: Color(red: 0.93, green: 0.95, blue: 0.98),
                hintText: Color(red: 0.55, green: 0.60, blue: 0.70),
                accent: Color(red: 0.32, green: 0.56, blue: 0.96),
                accentText: .white,
                candidateBarBackground: Color(red: 0.06, green: 0.07, blue: 0.09),
                drawerBackground: Color(red: 0.07, green: 0.08, blue: 0.10),
                keyShadow: Color.black.opacity(0.55)
            )
        }
    }
}
