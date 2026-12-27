import SwiftUI

/// 背景の鯉の色分け
enum KoikoiTone {
    case red, ink, pale, gold, shine, fin
}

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

    // 背景の鯉。値は PWA/styles.css の --koi-alpha / --grid / --veil と PWA/koi.js の COLORS に揃える
    static func koiOpacity(_ s: ColorScheme) -> Double { s == .dark ? 0.6 : 0.7 }
    static func grid(_ s: ColorScheme) -> Color { s == .dark ? Color(hex: 0x202020) : Color(hex: 0xF3F3F3) }
    static func veil(_ s: ColorScheme) -> Color { sidebar(s).opacity(0.72) }
    static func koi(_ tone: KoikoiTone, _ s: ColorScheme) -> Color {
        switch tone {
        case .red: return s == .dark ? Color(hex: 0xA8574F) : Color(hex: 0xDE978F)
        case .ink: return s == .dark ? Color(hex: 0x6F6D6B) : Color(hex: 0x828181)
        case .pale: return s == .dark ? Color(hex: 0x8B857A) : Color(hex: 0xD9D4CC)
        case .gold: return s == .dark ? Color(hex: 0x8F7A45) : Color(hex: 0xE2CC97)
        case .shine: return s == .dark ? Color(hex: 0xA8925A) : Color(hex: 0xEEDBA6)
        case .fin: return s == .dark ? Color(hex: 0x5C5A58) : Color(hex: 0xC4C2C0)
        }
    }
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
