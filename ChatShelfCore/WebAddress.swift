import Foundation

enum WebAddress {
    static let whatsApp = URL(string: "https://web.whatsapp.com/")!

    /// A desktop Safari user agent, so WhatsApp Web treats the window as a supported browser.
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15"

    /// WhatsApp Web's address that opens the chat with a phone number (digits only, country code first). It types nothing.
    static func chat(phone digits: String) -> URL { URL(string: "https://web.whatsapp.com/send?phone=\(digits)")! }

    /// The digits of a phone number written with its + country code ("+506 8734 9268"), or nil for anything else,
    /// so a number without its country code is never guessed into someone else's chat.
    static func phoneDigits(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("+"), trimmed.dropFirst().allSatisfy({ $0.isASCII && ($0.isNumber || " -().".contains($0)) }) else { return nil }
        let digits = trimmed.filter(\.isNumber)
        return (8...15).contains(digits.count) ? digits : nil
    }

    /// A link from Playa Pages' admin page, chatshelf://chat?account=Playa%20Pages&phone=50687349268&text=Hola: the account's name,
    /// the number (ASCII digits only, country code first) and the text for the message box. Nil for anything else.
    static func chatLink(_ url: URL) -> (account: String, phone: String, text: String)? {
        guard url.scheme?.lowercased() == "chatshelf", url.host?.lowercased() == "chat",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ name: String) -> String { items.first { $0.name == name }?.value ?? "" }
        let account = value("account"), phone = value("phone"), text = value("text")
        guard !account.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 4096,
              phone.allSatisfy({ $0.isASCII && $0.isNumber }), let digits = phoneDigits("+" + phone) else { return nil }
        return (account, digits, text)
    }

    /// Pages that open inside the account's window. Everything else opens in the person's browser.
    static func staysInApp(_ url: URL) -> Bool {
        switch url.scheme?.lowercased() {
        case "about", "data":
            return true
        case "blob":
            return URL(string: String(url.absoluteString.dropFirst("blob:".count))).map(staysInApp) ?? false
        case "https":
            return url.host?.lowercased() == "web.whatsapp.com"
        default:
            return false
        }
    }
}
