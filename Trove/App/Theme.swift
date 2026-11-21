import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Trove design tokens (spec §2). One action colour (ember); signal green is
/// status-only; the only gradients in the app are the title tint and boot bloom.
enum Theme {
    static let pitch = Color(hex: 0x07070A)
    static let bone = Color(hex: 0xF7F5F2)
    static let mist = Color(hex: 0xD7D3CD)
    static let ash = Color(hex: 0xA7A29B)
    static let slate = Color(hex: 0x8E8982)
    /// The house accent, used until a title's own colour is known.
    static let rose = Color(hex: 0xF0507F)
    // The action colour follows the title on screen (AppAccent), so every screen shares one colour.
    static var ember: Color { AppAccent.shared.color }
    static var emberLift: Color { AppAccent.shared.color.mix(with: .white, by: 0.18) }
    static var emberText: Color { AppAccent.shared.color.mix(with: .white, by: 0.12) }
    static let signal = Color(hex: 0x5BD6A8)
    static let glass = Color.white.opacity(0.12)
    static let glassLift = Color.white.opacity(0.20)
    static let hair = Color.white.opacity(0.10)

    // Legacy names used by screens not yet rebuilt.
    static let background = pitch
    static let surface = Color(hex: 0x15151A)
    static let surfaceElevated = Color(hex: 0x1D1D23)
    static var accent: Color { ember }
    static let textPrimary = bone
    static let textSecondary = ash
    static let textTertiary = slate

    static let easing = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.62)

    enum Radius {
        static let card: CGFloat = 14
        static let icon: CGFloat = 18
        static let sheet: CGFloat = 20
    }

    enum Spacing {
        static let rowGap: CGFloat = 48
        static let cardGap: CGFloat = 26
        static let edgePadding: CGFloat = 90
    }

    enum Metrics {
        static let posterSize = CGSize(width: 220, height: 330)
        static let thumb = CGSize(width: 236, height: 133)
        static let bandHeight: CGFloat = 200
    }

    enum Font {
        static func display(_ size: CGFloat) -> SwiftUI.Font {
            .custom("Bricolage Grotesque", size: size).weight(.heavy)
        }
        static func ui(_ size: CGFloat, _ weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
            .custom("Inter", size: size).weight(weight)
        }
    }
}
