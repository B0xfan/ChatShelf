import Foundation

enum AppearanceChoice: String, Codable, CaseIterable, Equatable {
    case automatic, light, dark

    var label: String {
        switch self {
        case .automatic: return "Automatic"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// Everything Chat Shelf remembers between launches. No logins live here: those stay in each
/// account's own WebKit data store.
struct ShelfState: Codable, Equatable {
    var book = AccountBook()
    /// Do Not Disturb for the whole app.
    var quiet = false
    var notificationsOn = true
    var soundOn = true
    var appearance = AppearanceChoice.automatic
    /// Data stores of removed accounts that WebKit hasn't deleted yet; retried on the next launch.
    var pendingStoreRemovals: [UUID] = []

    init() {}

    init(book: AccountBook) { self.book = book }

    private enum CodingKeys: String, CodingKey { case book, quiet, notificationsOn, soundOn, appearance, pendingStoreRemovals }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        book = try container.decodeIfPresent(AccountBook.self, forKey: .book) ?? AccountBook()
        quiet = try container.decodeIfPresent(Bool.self, forKey: .quiet) ?? false
        notificationsOn = try container.decodeIfPresent(Bool.self, forKey: .notificationsOn) ?? true
        soundOn = try container.decodeIfPresent(Bool.self, forKey: .soundOn) ?? true
        appearance = (try? container.decodeIfPresent(AppearanceChoice.self, forKey: .appearance)) ?? .automatic
        pendingStoreRemovals = try container.decodeIfPresent([UUID].self, forKey: .pendingStoreRemovals) ?? []
    }
}

/// Decides whether a message from WhatsApp Web becomes a Mac notification.
enum NotificationGate {
    static func shouldPost(_ state: ShelfState) -> Bool {
        state.notificationsOn && !state.quiet
    }

    static func shouldPlaySound(_ state: ShelfState) -> Bool {
        shouldPost(state) && state.soundOn
    }
}

/// A notification WhatsApp Web asked for, read from the injected script's message.
struct WebNotification: Equatable {
    static let maxLength = 300

    let title: String
    let body: String
    let tag: String

    init?(body message: Any) {
        guard let dict = message as? [String: Any], let title = dict["title"] as? String else { return nil }
        self.title = String(title.prefix(Self.maxLength))
        self.body = String(((dict["body"] as? String) ?? "").prefix(Self.maxLength))
        self.tag = String(((dict["tag"] as? String) ?? "").prefix(Self.maxLength))
    }
}
