import AppKit
import Combine
import WebKit

/// The Admin item: Playa Pages' admin page (playapages.com/admin) in the main pane (John approved 2026-12-15).
/// Its own saved data store, so John signs in once (the site's cookie lasts 30 days) and WhatsApp's logins never mix with it.
/// The page's title "(n) Admin" gives the waiting count for the sidebar badge.
@MainActor
final class AdminPage: NSObject, WKNavigationDelegate, WKUIDelegate {
    static let address = URL(string: "https://playapages.com/admin")!
    /// The real store's id, never used by an account. Test runs use a throwaway one, deleted afterward.
    static let realStoreID = UUID(uuidString: "2BB7B313-9D09-4E07-9D22-9032E71DAC7F")!
    /// Test runs only: what loads instead of the real admin page.
    static var testHTML = "<title>(2) Admin</title><body style='font:15px -apple-system;margin:32px'><h1>Playa Pages admin</h1><p>Stand-in page for test runs.</p>"

    enum Route: Equatable { case stay, chatLink, browser, ignore }

    /// Where a link clicked on the admin page goes: Playa Pages stays in the pane, a chatshelf:// link goes to the app's
    /// own link handling, other web, mail and phone links open outside, anything else is dropped.
    static func route(_ url: URL) -> Route {
        switch url.scheme?.lowercased() {
        case "chatshelf": return .chatLink
        case "about", "data", "blob": return .stay
        case "https" where url.host?.lowercased() == address.host: return .stay
        case "http", "https", "mailto", "tel": return .browser
        default: return .ignore
        }
    }

    let webView: WKWebView
    let storeID: UUID
    private let mode: RunMode
    private let onWaiting: (Int) -> Void
    private let onChatLink: (URL) -> Void
    private var titleWatch: AnyCancellable?

    init(mode: RunMode, onWaiting: @escaping (Int) -> Void, onChatLink: @escaping (URL) -> Void) {
        self.mode = mode
        self.onWaiting = onWaiting
        self.onChatLink = onChatLink
        storeID = mode == .real ? Self.realStoreID : UUID()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: storeID)
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        titleWatch = webView.publisher(for: \.title, options: [.initial, .new])
            .receive(on: RunLoop.main)
            .sink { [weak self] title in self?.onWaiting(UnreadCount.fromTitle(title)) }
        load()
    }

    func load() {
        switch mode {
        case .real: webView.load(URLRequest(url: Self.address))
        case .test: webView.loadHTMLString(Self.testHTML, baseURL: Self.address)
        }
    }

    func reload() {
        // The test page is built from text, so a plain reload would ask the network for the real address.
        if mode == .test || webView.url == nil { load() } else { webView.reload() }
    }

    func tearDown() {
        titleWatch = nil
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        let route = Self.route(url)
        // Frames inside the page (an embed) load where they are, but never fire a chatshelf:// link.
        if action.targetFrame?.isMainFrame == false { return route == .chatLink ? .cancel : .allow }
        switch route {
        case .stay: return .allow
        case .chatLink: onChatLink(url)
        case .browser: if mode == .real { NSWorkspace.shared.open(url) }
        case .ignore: break
        }
        return .cancel
    }

    /// A link that asks for a new window (target=_blank) goes the same way as a click.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            switch Self.route(url) {
            case .stay: webView.load(action.request)
            case .chatLink: onChatLink(url)
            case .browser: if mode == .real { NSWorkspace.shared.open(url) }
            case .ignore: break
            }
        }
        return nil
    }

    /// The page asks "are you sure?" before Revoke owner and Take off the site. No box (test runs): the answer is no.
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        guard mode == .real, let window = webView.window else { return false }
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    /// After a crash the page loads again, so the badge keeps counting; a second crash within a minute waits for Reload.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        defer { lastCrash = Date() }
        if lastCrash.map({ Date().timeIntervalSince($0) < 60 }) != true { reload() }
    }
    private var lastCrash: Date?
}
