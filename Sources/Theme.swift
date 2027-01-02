// Talk & Translate · v0.16
// Renkler açık ve koyu temaya göre kendiliğinden değişir. Vurgu rengi (mavi/yeşil) Ayarlar'dan seçilir.
import SwiftUI
import UIKit

enum AppTheme: String, CaseIterable, Identifiable {
    case light, system, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .light: return "Işık"
        case .system: return "Sistem"
        case .dark: return "Karanlık"
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .system: return nil
        case .dark: return .dark
        }
    }
}

enum AccentChoice: String, CaseIterable, Identifiable {
    case blue, green
    var id: String { rawValue }
    var title: String { self == .blue ? "Mavi" : "Yeşil" }
    var color: Color { self == .blue ? Color(hex: 0x1D4ED8) : Color(hex: 0x0B7A55) }
}

enum Theme {
    /// Ayarlar'daki seçim; kök görünüm değişince yeniden çizildiği için her yerde güncel kalır.
    static var accentChoice: AccentChoice {
        AccentChoice(rawValue: UserDefaults.standard.string(forKey: "accentChoice") ?? "") ?? .blue
    }

    static var accent: Color { accentChoice.color }
    static var sky: Color { accentChoice == .blue ? Color(hex: 0x3B8CF0) : Color(hex: 0x19A974) }
    static var accentSoft: Color {
        accentChoice == .blue
            ? Color(light: 0xE8EEFD, dark: 0x1B2A4D)
            : Color(light: 0xE3F5EE, dark: 0x133A2C)
    }

    static let ink = Color(light: 0x0F172A, dark: 0xF1F5F9)
    static let ground = Color(light: 0xF6F7F9, dark: 0x0B1220)
    static let card = Color(light: 0xFFFFFF, dark: 0x151E2E)
    static let line = Color(light: 0xE2E6EC, dark: 0x263247)
    static let muted = Color(light: 0x64748B, dark: 0x94A3B8)
    static let body = Color(light: 0x475569, dark: 0xCBD5E1)
    static let night = Color(hex: 0x0F172A)
    static let nightChip = Color(hex: 0x1E2A4A)
    static let nightText = Color(hex: 0x9FB4FF)
    static let nightMuted = Color(hex: 0x94A3B8)
    static let live = Color(hex: 0xE0622B)
    static let green = Color(hex: 0x0B7A55)
    static let danger = Color(light: 0xB42318, dark: 0xF87171)
    static let dangerSoft = Color(light: 0xFDECEC, dark: 0x3B1518)
    static let greenSoft = Color(light: 0xE3F5EE, dark: 0x133A2C)

    /// Rakiplerdeki gibi üstten açık maviye geçen zemin (koyu temada lacivert)
    static var skyGround: LinearGradient {
        let top: Color = accentChoice == .blue
            ? Color(light: 0xD6E8FF, dark: 0x13254A)
            : Color(light: 0xD5F3E6, dark: 0x0F3326)
        return LinearGradient(colors: [top, Color(light: 0xEEF4FD, dark: 0x0E182B), ground],
                              startPoint: .top, endPoint: .bottom)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// Açık ve koyu temada farklı renk
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: 1)
        })
    }
}
