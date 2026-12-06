import Foundation

/// Unread counts, read from WhatsApp Web's page title, for example "(3) WhatsApp".
enum UnreadCount {
    static let cap = 9_999

    static func fromTitle(_ title: String?) -> Int {
        guard let title else { return 0 }
        let text = title.drop { $0.isWhitespace }
        guard text.first == "(", let close = text.firstIndex(of: ")") else { return 0 }
        let digits = text[text.index(after: text.startIndex)..<close]
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return 0 }
        guard let value = Int(digits) else { return cap }
        return min(value, cap)
    }

    /// Adds up only accounts still on the shelf.
    static func total(_ counts: [UUID: Int], in book: AccountBook) -> Int {
        book.accounts.reduce(0) { $0 + max(0, counts[$1.id] ?? 0) }
    }

    static func dockBadge(total: Int) -> String? {
        guard total > 0 else { return nil }
        return total > 999 ? "999+" : "\(total)"
    }

    static func badgeText(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count > 99 ? "99+" : "\(count)"
    }

    static func headerText(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return "\(count) unread"
    }

    /// The next account with unread chats after `current`, going down (+1) or up (-1) the shelf and
    /// wrapping around. Accounts without unread are skipped. nil when no account has unread.
    static func nextUnread(after current: UUID?, step: Int, counts: [UUID: Int], in book: AccountBook) -> UUID? {
        let accounts = book.accounts
        guard !accounts.isEmpty else { return nil }
        let start = accounts.firstIndex { $0.id == current } ?? (step > 0 ? accounts.count - 1 : 0)
        for offset in 1...accounts.count {
            let index = ((start + offset * step) % accounts.count + accounts.count) % accounts.count
            if (counts[accounts[index].id] ?? 0) > 0 { return accounts[index].id }
        }
        return nil
    }
}
