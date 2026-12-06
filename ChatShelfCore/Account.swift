import Foundation

/// Whether a WhatsApp account is a personal number or a WhatsApp Business number.
enum AccountKind: String, Codable, CaseIterable, Equatable {
    case personal
    case business

    var label: String {
        switch self {
        case .personal: return "Personal"
        case .business: return "Business"
        }
    }

    /// The plain letter on the sidebar tile. Never an official logo.
    var badgeLetter: String { "W" }
}

/// A color picked for an account's tile. No color means the kind's own green or teal.
enum AccountColor: String, Codable, CaseIterable, Equatable {
    case green, teal, blue, purple, orange, graphite

    var label: String { rawValue.capitalized }

    /// Six tile colors, each a step apart in lightness as well as hue (L* 51, 48, 45, 40, 36, 30), all keeping
    /// the white letters at 4.3:1 or better and standing off a dark background (L* 15).
    var hex: UInt32 {
        switch self {
        case .green: return 0x1F8A5B
        case .teal: return 0x0F6B63
        case .blue: return 0x2F6FD0
        case .purple: return 0x53309C
        case .orange: return 0xA8520C
        case .graphite: return 0x55555B
        }
    }
}

/// One WhatsApp login on the shelf.
struct Account: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var kind: AccountKind
    /// The WebKit data store this account signs in with. Unique per account and never reused,
    /// so two accounts can never share cookies or a login.
    let dataStoreID: UUID
    /// No notifications or sounds for this account; its unread count still shows.
    var muted = false
    var color: AccountColor?
    /// This account's page zoom (View › Make Text Bigger). 1 is actual size.
    var zoom: Double = 1

    init(id: UUID = UUID(), name: String, kind: AccountKind, dataStoreID: UUID = UUID()) {
        self.id = id
        self.name = name
        self.kind = kind
        self.dataStoreID = dataStoreID
    }

    /// The tile's color: the one picked, or green for Personal and teal for Business.
    var tileColor: AccountColor { color ?? (kind == .business ? .teal : .green) }

    private enum CodingKeys: String, CodingKey { case id, name, kind, dataStoreID, muted, color, zoom }

    // Files saved before muted, color and zoom existed still load; an unknown color falls back to the default.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(AccountKind.self, forKey: .kind)
        dataStoreID = try container.decode(UUID.self, forKey: .dataStoreID)
        muted = try container.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        color = try? container.decodeIfPresent(AccountColor.self, forKey: .color)
        zoom = TextSize.clamp((try? container.decodeIfPresent(Double.self, forKey: .zoom)) ?? 1)
    }
}

/// Text size steps for View › Make Text Bigger and Smaller, the same steps as Safari.
enum TextSize {
    static let steps: [Double] = [0.5, 0.75, 0.85, 1, 1.15, 1.25, 1.5, 1.75, 2, 2.5, 3]

    static func bigger(_ zoom: Double) -> Double { steps.first { $0 > zoom + 0.001 } ?? steps.last! }
    static func smaller(_ zoom: Double) -> Double { steps.last { $0 < zoom - 0.001 } ?? steps.first! }
    static func clamp(_ zoom: Double) -> Double { zoom.isFinite ? min(max(zoom, steps.first!), steps.last!) : 1 }
}
