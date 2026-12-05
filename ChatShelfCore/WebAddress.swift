import Foundation

enum WebAddress {
    static let whatsApp = URL(string: "https://web.whatsapp.com/")!

    /// A desktop Safari user agent, so WhatsApp Web treats the window as a supported browser.
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15"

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
