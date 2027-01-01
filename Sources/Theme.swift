// Talk & Translate · v0.3
import SwiftUI

enum Theme {
    static let accent = Color(hex: 0x1D4ED8)
    static let ink = Color(hex: 0x0F172A)
    static let ground = Color(hex: 0xF6F7F9)
    static let card = Color.white
    static let line = Color(hex: 0xE2E6EC)
    static let muted = Color(hex: 0x64748B)
    static let body = Color(hex: 0x475569)
    static let night = Color(hex: 0x0F172A)
    static let nightChip = Color(hex: 0x1E2A4A)
    static let nightText = Color(hex: 0x9FB4FF)
    static let nightMuted = Color(hex: 0x94A3B8)
    static let accentSoft = Color(hex: 0xE8EEFD)
    static let live = Color(hex: 0xE0622B)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
