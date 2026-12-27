import SwiftUI

enum Theme {
    static let accent = Color(hex: 0x2F6FEB)

    static func bg(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x191919) : Color(hex: 0xFFFFFF) }
    static func sidebar(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x1F1F1F) : Color(hex: 0xFAFAF9) }
    static func text(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0xE8E8E8) : Color(hex: 0x1A1A1A) }
    static func sub(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x8A8A8A) : Color(hex: 0x8C8C8C) }
    static func border(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x2C2C2C) : Color(hex: 0xECECEC) }
    static func hover(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x262626) : Color(hex: 0xF2F2F0) }
    static func selected(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x2F2F2F) : Color(hex: 0xEFEFED) }
    static func code(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x232323) : Color(hex: 0xF5F5F4) }

    // 背景の鯉の影。値は PWA/styles.css の --koi / --koi-alpha / --veil と揃える
    static func koi(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0xF2EBDA) : Color(hex: 0x1E1A14) }
    static func koiOpacity(_ s: ColorScheme) -> Double { s == .dark ? 0.09 : 0.1 }
    static func veil(_ s: ColorScheme) -> Color { (s == .dark ? Color(hex: 0x303030) : Color(hex: 0xECECE8)).opacity(0.3) }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}
