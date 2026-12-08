import SwiftUI

/// "Night track" design tokens shared by the iPhone and Watch apps.
enum Theme {
    static let background = Color.black
    static let panel = Color(hex: 0x12110F)
    static let panelBorder = Color(hex: 0x2A2620)
    /// Brand accent: buttons, highlights, active tabs, charts.
    static let gold = Color(hex: 0xD4AF37)
    static let paleGold = Color(hex: 0xF1D27A)
    static let dimGold = Color(hex: 0x7A6A2E)
    /// Meaning colours: on pace / green recovery. Never used as decoration.
    static let neonGreen = Color(hex: 0x39FF88)
    static let signalRed = Color(hex: 0xFF3B4E)
    static let amber = Color(hex: 0xFFC53D)
    static let strainBlue = Color(hex: 0x3DA9FF)
    static let text = Color.white
    static let secondaryText = Color(hex: 0xA39C8E)

    /// Large, rounded, monospaced numbers so digits never jump while running.
    static func number(_ size: CGFloat, weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }

    static func label(_ size: CGFloat = 13) -> Font {
        .system(size: size, weight: .semibold, design: .rounded)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
