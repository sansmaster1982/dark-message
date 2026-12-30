import SwiftUI
import UIKit

/// Shared visual roles. Dynamic colors keep light mode legible without making
/// every screen choose its own palette. System text styles retain Dynamic Type.
enum AppTheme {
    static let displayFont = Font.custom("Onest-Regular", size: 34, relativeTo: .largeTitle).weight(.semibold)
    static let titleFont = Font.custom("Onest-Regular", size: 28, relativeTo: .title).weight(.semibold)
    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 255) / 255,
                green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255,
                alpha: 1
            )
        })
    }

    static let primary = adaptive(light: 0xA95132, dark: 0xE7A17F)
    static let primaryDark = adaptive(light: 0x71331D, dark: 0xB96340)
    static let onPrimary = adaptive(light: 0xFFFFFF, dark: 0x251A15)
    static let surface = adaptive(light: 0xFFFDF8, dark: 0x202428)
    static let surfaceVariant = adaptive(light: 0xEBE7DE, dark: 0x292E32)
    static let background = adaptive(light: 0xF5F2EB, dark: 0x16191C)
    static let onSurface = Color(uiColor: .label)
    static let onSurfaceVariant = Color(uiColor: .secondaryLabel)
    static let border = adaptive(light: 0xCCC5B9, dark: 0x485055)
    static let error = adaptive(light: 0xB33030, dark: 0xFFB4A9)
    static let success = adaptive(light: 0x326A50, dark: 0x8BC9A6)

    // Existing call sites keep their names while adopting the same roles.
    static let lightBackground = background
    static let lightSurface = surface
    static let lightSurfaceVariant = surfaceVariant
    static let lightOnSurface = onSurface
}

/// A restrained raised edge and a short downward press communicate an action.
struct DarkMessageButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? AppTheme.onPrimary : AppTheme.onSurfaceVariant)
            .frame(maxWidth: .infinity, minHeight: 24)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isEnabled ? AppTheme.primaryDark : AppTheme.surfaceVariant)
                    .offset(y: isEnabled && !configuration.isPressed ? 3 : 0)
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isEnabled ? AppTheme.primary : AppTheme.surfaceVariant)
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(isEnabled ? 0.16 : 0), lineWidth: 1)
                    }
            }
            .offset(y: configuration.isPressed && isEnabled ? 2 : 0)
            .padding(.bottom, 3)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    func darkMessageCard() -> some View {
        self
            .padding(16)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(AppTheme.border.opacity(0.45), lineWidth: 0.5)
            }
    }
}
