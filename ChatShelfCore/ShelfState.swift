import Foundation

enum AppearanceChoice: String, Codable, CaseIterable, Equatable {
    case automatic, light, dark

    var label: String {
        switch self {
        case .automatic: return "System"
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
    /// The chat bubble with the unread count in the Mac's menu bar. Off until turned on in Settings.
    var menuBarIcon = false
    /// Brings Chat Shelf forward from any app. None until one is recorded in Settings.
    var shortcut: KeyShortcut?
    /// When off, every agent request is refused.
    var agentAccess = true
    /// iPhone only: chats are covered whenever Chat Shelf leaves the screen, so the app switcher never shows them.
    var hideWhenLeaving = true
    /// Data stores of removed accounts that WebKit hasn't deleted yet; retried on the next launch.
    var pendingStoreRemovals: [UUID] = []

    init() {}

    init(book: AccountBook) { self.book = book }

    private enum CodingKeys: String, CodingKey { case book, quiet, notificationsOn, soundOn, appearance, menuBarIcon, shortcut, agentAccess, hideWhenLeaving, pendingStoreRemovals }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        book = try container.decodeIfPresent(AccountBook.self, forKey: .book) ?? AccountBook()
        quiet = try container.decodeIfPresent(Bool.self, forKey: .quiet) ?? false
        notificationsOn = try container.decodeIfPresent(Bool.self, forKey: .notificationsOn) ?? true
        soundOn = try container.decodeIfPresent(Bool.self, forKey: .soundOn) ?? true
        appearance = (try? container.decodeIfPresent(AppearanceChoice.self, forKey: .appearance)) ?? .automatic
        menuBarIcon = (try? container.decodeIfPresent(Bool.self, forKey: .menuBarIcon)) ?? false
        shortcut = try? container.decodeIfPresent(KeyShortcut.self, forKey: .shortcut)
        agentAccess = (try? container.decodeIfPresent(Bool.self, forKey: .agentAccess)) ?? true
        hideWhenLeaving = (try? container.decodeIfPresent(Bool.self, forKey: .hideWhenLeaving)) ?? true
        pendingStoreRemovals = try container.decodeIfPresent([UUID].self, forKey: .pendingStoreRemovals) ?? []
    }
}

/// A key combination for the shortcut from anywhere: the Mac's key code, the modifier keys
/// (NSEvent modifier flags) and the key as typed, for showing it.
struct KeyShortcut: Codable, Equatable {
    var keyCode: UInt16
    var modifiers: UInt
    var key: String

    static let control: UInt = 1 << 18, option: UInt = 1 << 19, shift: UInt = 1 << 17, command: UInt = 1 << 20

    /// "⌃⌥W", in the Mac's usual modifier order.
    var display: String {
        [(Self.control, "⌃"), (Self.option, "⌥"), (Self.shift, "⇧"), (Self.command, "⌘")]
            .filter { modifiers & $0.0 != 0 }.map(\.1).joined() + key.uppercased()
    }

    /// Carbon's modifier bits, for RegisterEventHotKey.
    var carbonModifiers: UInt32 {
        (modifiers & Self.command != 0 ? 0x100 : 0) | (modifiers & Self.shift != 0 ? 0x200 : 0)
            | (modifiers & Self.option != 0 ? 0x800 : 0) | (modifiers & Self.control != 0 ? 0x1000 : 0)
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
