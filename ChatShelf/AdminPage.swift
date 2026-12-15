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

    /// Where a link clicked on the admin page goes: only https Playa Pages stays in the pane, a chatshelf:// link goes to
    /// the app's own link handling, other web, mail and phone links open outside, anything else (data:, blob:, file:) is dropped,
    /// so no other page can show under the "playapages.com" title and ask for the admin password.
    static func route(_ url: URL) -> Route {
        switch url.scheme?.lowercased() {
        case "chatshelf": return .chatLink
        case "https" where url.host?.lowercased() == address.host && url.port == nil: return .stay
        case "http", "https", "mailto", "tel": return .browser
        default: return .ignore
        }
    }

    /// Whether a page may load: https Playa Pages anywhere; about:blank in the main frame only before anything has loaded;
    /// frames inside the page may also be about:blank or about:srcdoc (they share the page's own origin).
    static func allows(_ url: URL, mainFrame: Bool, firstLoad: Bool) -> Bool {
        if route(url) == .stay { return true }
        guard url.scheme?.lowercased() == "about" else { return false }
        return mainFrame ? firstLoad && url.absoluteString == "about:blank" : true
    }

    /// Only Playa Pages' own https page may open an "are you sure?" or notice box.
    static func trusted(scheme: String, host: String, port: Int) -> Bool {
        scheme == "https" && host.lowercased() == address.host && (port == 0 || port == 443)
    }

    let webView: WKWebView
    let storeID: UUID
    private let mode: RunMode
    private let onChange: (_ waiting: Int?, _ host: String) -> Void
    private let onChatLink: (URL) -> Void
    /// Called after each load: true when it failed (offline), so the pane offers Try Again.
    var onLoaded: ((_ failed: Bool) -> Void)?
    private var titleWatch: AnyCancellable?

    /// `onChange`: the waiting count from the title, and the host of the page really shown (for the window's subtitle).
    init(mode: RunMode, onChange: @escaping (_ waiting: Int?, _ host: String) -> Void, onChatLink: @escaping (URL) -> Void) {
        self.mode = mode
        self.onChange = onChange
        self.onChatLink = onChatLink
        storeID = mode == .real ? Self.realStoreID : UUID()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: storeID)
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        titleWatch = webView.publisher(for: \.title, options: [.initial, .new])
            .combineLatest(webView.publisher(for: \.url, options: [.initial, .new]))
            .receive(on: RunLoop.main)
            // Only /admin's title carries the count; on another page (a listing) the last count is kept.
            .sink { [weak self] title, url in
                self?.onChange(url?.path.hasPrefix(Self.address.path) == true ? UnreadCount.fromTitle(title) : nil, url?.host ?? "")
            }
        load()
    }

    func load() {
        switch mode {
        case .real: webView.load(URLRequest(url: Self.address))
        case .test: webView.loadHTMLString(Self.testHTML, baseURL: Self.address)
        }
    }

    /// Back to /admin from another Playa Pages page, so the count and the site's 30-second check run again.
    func backToAdmin() {
        if webView.url?.path.hasPrefix(Self.address.path) == false { load() }
    }

    /// Reloads the admin page; from another Playa Pages page (a listing, the home page after Sign out) it goes back to /admin.
    /// The test page is built from text, so a plain reload would ask the network for the real address.
    func reload() {
        if mode == .test || webView.url?.path.hasPrefix(Self.address.path) != true { load() } else { webView.reload() }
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
        let mainFrame = action.targetFrame?.isMainFrame ?? true
        if Self.allows(url, mainFrame: mainFrame, firstLoad: webView.url == nil) { return .allow }
        // A frame inside the page never opens anything else, not even a chatshelf:// link.
        guard mainFrame else { return .cancel }
        switch Self.route(url) {
        case .stay: return .allow
        case .chatLink: onChatLink(url)
        case .browser: if mode == .real { NSWorkspace.shared.open(url) }
        case .ignore: break
        }
        return .cancel
    }

    /// A link that asks for a new window (target=_blank) loads here instead, so the check above routes it like a click.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(action.request)
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { onLoaded?(false) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    private func failed(_ error: Error) {
        let error = error as NSError
        // A load cut short (a reload, a link sent elsewhere: WebKit 102) is not a failure.
        if error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && error.code == 102) { return }
        onLoaded?(true)
    }

    /// The page asks "are you sure?" before Revoke owner and Take off the site. No box (test runs): the answer is no.
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        guard Self.trusted(scheme: frame.securityOrigin.protocol, host: frame.securityOrigin.host, port: frame.securityOrigin.port),
              mode == .real, let window = webView.window else { return false }
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        guard Self.trusted(scheme: frame.securityOrigin.protocol, host: frame.securityOrigin.host, port: frame.securityOrigin.port),
              mode == .real, let window = webView.window else { return }
        let alert = NSAlert()
        alert.messageText = message
        _ = await alert.beginSheetModal(for: window)
    }

    /// After a crash the page loads again, so the badge keeps counting; a second crash within a minute waits for Reload.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        defer { lastCrash = Date() }
        if lastCrash.map({ Date().timeIntervalSince($0) < 60 }) != true { reload() }
    }
    private var lastCrash: Date?
}
