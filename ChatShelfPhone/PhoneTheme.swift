import SwiftUI
import UIKit

/// Colors from the approved iPhone mockups, with dark partners. Account colors come from ChatShelfCore.
enum PhoneTheme {
    static let tint = dynamic(light: 0x1F8A5B, dark: 0x3DBE84)
    static let badge = Color(hex: 0xE31B23)
    /// A muted account's count: still there, but not calling for attention.
    static let badgeMuted = Color(hex: 0x8E8E93)
    static let line = Color(.systemGray5)
    /// WhatsApp's chat background (measured on John's 8:28 screenshot), so an open chat runs to the screen's edges.
    static let chatBackground = dynamic(light: 0xF4F1EC, dark: 0x0B141A)
    static let card = dynamic(light: 0xE8F6EE, dark: 0x1F3A2C)
    static let cardTitle = dynamic(light: 0x145C3D, dark: 0x7FD4A8)

    static func color(_ color: AccountColor) -> Color { Color(hex: color.hex) }
    static func color(for account: Account) -> Color { color(account.tileColor) }

    /// The letters on an account's tile: the first letter of its first two words ("Playa Pages" is PP).
    static func initials(_ name: String) -> String {
        name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }

    static func scheme(_ choice: AppearanceChoice) -> ColorScheme? {
        switch choice {
        case .automatic: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}
