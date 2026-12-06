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

    init(id: UUID = UUID(), name: String, kind: AccountKind, dataStoreID: UUID = UUID()) {
        self.id = id
        self.name = name
        self.kind = kind
        self.dataStoreID = dataStoreID
    }

    private enum CodingKeys: String, CodingKey { case id, name, kind, dataStoreID, muted, color }

    // Files saved before muted and color existed still load; an unknown color falls back to the default.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(AccountKind.self, forKey: .kind)
        dataStoreID = try container.decode(UUID.self, forKey: .dataStoreID)
        muted = try container.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        color = try? container.decodeIfPresent(AccountColor.self, forKey: .color)
    }
}
