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
}
