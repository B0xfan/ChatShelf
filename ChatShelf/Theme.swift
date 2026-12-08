import AppKit
import SwiftUI

/// Colors and sizes from the approved mockup, with dark-mode partners.
enum Theme {
    static let sidebarWidth: CGFloat = 118
    static let tileWidth: CGFloat = 96
    static let sheetWidth: CGFloat = 420

    static let personal = Color(hex: 0x1F8A5B)
    static let business = Color(hex: 0x0F6B63)
    static let badge = Color(hex: 0xE31B23)
    /// A muted account's count: still there, but not calling for attention.
    static let badgeMuted = Color(hex: 0x8E8E93)
    static let warning = Color(hex: 0xC25A00)
    static let warningText = dynamic(light: 0x8A3F00, dark: 0xFFB066)

    static let sidebar = dynamic(light: 0xECECEF, dark: 0x252527)
    static let tileSelected = dynamic(light: 0xFFFFFF, dark: 0x3A3A3C)
    static let line = dynamic(light: 0xD8D8DC, dark: 0x3D3D40)
    static let tileBorder = dynamic(light: 0xD2D2D7, dark: 0x4A4A4E)
    static let main = dynamic(light: 0xFFFFFF, dark: 0x1E1E1E)
    static let sheet = dynamic(light: 0xF7F7F8, dark: 0x2A2A2C)
    static let pill = dynamic(light: 0xFFFFFF, dark: 0x3A3A3C)
    static let primaryText = dynamic(light: 0x1D1D1F, dark: 0xF5F5F7)
    static let secondaryText = dynamic(light: 0x6E6E73, dark: 0x98989D)
    static let tileText = dynamic(light: 0x3A3A3C, dark: 0xD1D1D6)
    static let placeholderArt = dynamic(light: 0xE8F6EE, dark: 0x1F3A2C)

    // Drafts page, from the approved mockup (2026-12-07).
    static let draftsBackground = dynamic(light: 0xFAFAFA, dark: 0x1A1A1A)
    static let card = dynamic(light: 0xFFFFFF, dark: 0x262628)
    static let cardBorder = dynamic(light: 0xE5E5EA, dark: 0x3D3D40)
    static let theirBubble = dynamic(light: 0xF2F2F4, dark: 0x333336)
    static let replyBubble = dynamic(light: 0xE3F2EB, dark: 0x1F3A2C)
    static let replyText = dynamic(light: 0x1F8A5B, dark: 0x5FCF97)
    static let buttonBorder = dynamic(light: 0xC7C7CC, dark: 0x545458)
    static let noteFill = dynamic(light: 0xFFF4E0, dark: 0x3A2E14)
    static let noteBorder = dynamic(light: 0xF0C36D, dark: 0x7A5A1E)
    static let noteText = dynamic(light: 0x6B4500, dark: 0xFFD58A)
    // Drafts card redesign (approved 2026-12-07 20:24): the blue "Before you send" bar and the grey photo or voice note label.
    static let beforeFill = dynamic(light: 0xE8F0FB, dark: 0x1B2A3D)
    static let beforeBorder = dynamic(light: 0x9FBBE0, dark: 0x35507A)
    static let beforeText = dynamic(light: 0x1D3A63, dark: 0xA9C8F0)
    static let chip = dynamic(light: 0xE5E5EA, dark: 0x48484C)
    static let staleFill = dynamic(light: 0xFDECEC, dark: 0x3A1C1C)
    static let staleBorder = dynamic(light: 0xE8A3A3, dark: 0x7A3434)
    static let staleText = dynamic(light: 0x7A1A1A, dark: 0xFFB4B4)

    static func color(for account: Account) -> Color {
        guard let color = account.color else { return account.kind == .business ? business : personal }
        return Color(nsColor: nsColor(color))
    }

    static func nsColor(_ color: AccountColor) -> NSColor { NSColor(hex: color.hex) }

    /// A colored dot for the Color menu. Not a template image, so the menu keeps its color.
    static func swatch(_ color: AccountColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            nsColor(color).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
        return image
    }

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
