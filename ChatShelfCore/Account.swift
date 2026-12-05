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

/// One WhatsApp login on the shelf.
struct Account: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var kind: AccountKind
    /// The WebKit data store this account signs in with. Unique per account and never reused,
    /// so two accounts can never share cookies or a login.
    let dataStoreID: UUID

    init(id: UUID = UUID(), name: String, kind: AccountKind, dataStoreID: UUID = UUID()) {
        self.id = id
        self.name = name
        self.kind = kind
        self.dataStoreID = dataStoreID
    }
}
