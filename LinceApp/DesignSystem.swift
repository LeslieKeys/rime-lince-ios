import SwiftUI

enum LinceBrand {
    static let primary = Color(red: 0.11, green: 0.56, blue: 0.40)
    static let primaryDark = Color(red: 0.06, green: 0.36, blue: 0.26)
    static let gradient = LinearGradient(
        colors: [Color(red: 0.13, green: 0.62, blue: 0.45), Color(red: 0.07, green: 0.39, blue: 0.28)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

/// iOS Settings-style rounded colored icon badge.
struct SettingsIconBadge: View {
    let systemName: String
    let color: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Compact pill badge used for status or active value display.
struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
    }
}

/// Reusable App Logo view with graceful fallback.
struct LinceLogoView: View {
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let uiImage = UIImage(named: "LinceLogo") {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                ZStack {
                    LinceBrand.gradient
                    Image(systemName: "keyboard.badge.ellipsis")
                        .font(.system(size: size * 0.44, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
