import AppKit
import SwiftUI

/// Colors and sizes from the approved mockup, with dark-mode partners.
enum Theme {
    static let sidebarWidth: CGFloat = 118
    static let tileWidth: CGFloat = 96
    static let headerHeight: CGFloat = 40
    static let sheetWidth: CGFloat = 440

    static let personal = Color(hex: 0x1F8A5B)
    static let business = Color(hex: 0x0F6B63)
    static let badge = Color(hex: 0xE31B23)

    static let sidebar = dynamic(light: 0xECECEF, dark: 0x252527)
    static let tileSelected = dynamic(light: 0xFFFFFF, dark: 0x3A3A3C)
    static let line = dynamic(light: 0xD8D8DC, dark: 0x3D3D40)
    static let tileBorder = dynamic(light: 0xD2D2D7, dark: 0x4A4A4E)
    static let header = dynamic(light: 0xFAFAFA, dark: 0x232325)
    static let headerLine = dynamic(light: 0xE5E5EA, dark: 0x38383B)
    static let main = dynamic(light: 0xFFFFFF, dark: 0x1E1E1E)
    static let sheet = dynamic(light: 0xF7F7F8, dark: 0x2A2A2C)
    static let sheetBar = dynamic(light: 0xFBFBFC, dark: 0x2F2F31)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x3A3A3C)
    static let pill = dynamic(light: 0xFFFFFF, dark: 0x3A3A3C)
    static let primaryText = dynamic(light: 0x1D1D1F, dark: 0xF5F5F7)
    static let secondaryText = dynamic(light: 0x6E6E73, dark: 0x98989D)
    static let tileText = dynamic(light: 0x3A3A3C, dark: 0xD1D1D6)
    static let placeholderArt = dynamic(light: 0xE8F6EE, dark: 0x1F3A2C)

    static func color(for kind: AccountKind) -> Color { kind == .business ? business : personal }

    static func kindText(_ kind: AccountKind) -> Color {
        kind == .business ? dynamic(light: 0x0F6B63, dark: 0x5FC7B9) : secondaryText
    }

    static func kindFill(_ kind: AccountKind) -> Color {
        kind == .business ? business.opacity(0.14) : Color.primary.opacity(0.08)
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light)
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }
}
