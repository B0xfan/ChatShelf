import AppKit
import Combine
import WebKit

/// One account's WhatsApp Web page, in its own WebKit data store.
@MainActor
final class AccountPage: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    let accountID: UUID
    let dataStoreID: UUID
    let webView: WKWebView
    private let mode: RunMode
    private weak var model: ShelfModel?
    private var titleWatch: AnyCancellable?
    /// Pages finished loading, counted for the self-test.
    private(set) var loads = 0
    private var fakeName: String
    private var fakeUnread: Int

    init(account: Account, mode: RunMode, model: ShelfModel, fakeUnread: Int = 0) {
        accountID = account.id
        dataStoreID = account.dataStoreID
        self.mode = mode
        self.model = model
        fakeName = account.name
        self.fakeUnread = fakeUnread

        let configuration = WKWebViewConfiguration()
        // One store per account, so logins never mix. Test runs use throwaway ids that are deleted afterward.
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: account.dataStoreID)
        let scripts = WKUserContentController()
        scripts.addUserScript(WKUserScript(source: Bridge.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        configuration.userContentController = scripts
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = WebAddress.userAgent
        webView.allowsBackForwardNavigationGestures = false
        super.init()
        scripts.add(WeakScriptHandler(self), name: Bridge.handlerName)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        titleWatch = webView.publisher(for: \.title, options: [.initial, .new])
            .receive(on: RunLoop.main)
            .sink { [weak self] title in
                guard let self else { return }
                self.model?.setUnread(UnreadCount.fromTitle(title), for: self.accountID)
            }
    }

    func load() {
        switch mode {
        case .real: webView.load(URLRequest(url: WebAddress.whatsApp))
        case .test: webView.loadHTMLString(FakePage.html(name: fakeName, unread: fakeUnread), baseURL: FakePage.baseURL)
        }
    }

    func reload() {
        // The fake test page is built from text, so a plain reload would ask the network for its web address. Load it again instead.
        if mode == .test || webView.url == nil { load() } else { webView.reload() }
    }

    func renamed(_ name: String) { fakeName = name }

    /// Lets go of the page so its data store can be deleted.
    func tearDown() {
        titleWatch = nil
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.configuration.userContentController.removeAllUserScripts()
        webView.removeFromSuperview()
    }

    // MARK: WhatsApp Web asking for a notification

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let notice = WebNotification(body: message.body) else { return }
        model?.received(notice, from: accountID)
    }

    // MARK: Navigation: WhatsApp stays in the window, other links open in the browser

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        let mainFrame = action.targetFrame?.isMainFrame ?? true
        if !mainFrame { return .allow }
        if WebAddress.staysInApp(url) || (mode == .test && url.host == FakePage.baseURL.host) {
            return .allow
        }
        if mode == .real, ["http", "https", "mailto", "tel"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.open(url)
        }
        return .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loads += 1
        model?.pageLoaded(accountID, failed: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    private func failed(_ error: Error) {
        let error = error as NSError
        // A load cut short (a reload; WebKit error 102 if a turned-away link is ever reported) is not a failure.
        if error.code == NSURLErrorCancelled || (error.domain == "WebKitErrorDomain" && error.code == 102) { return }
        model?.pageLoaded(accountID, failed: true)
    }

    /// Test runs only: points the page at an address that can never load, to see the failed-load state.
    func loadUnreachableForTest() {
        guard mode == .test else { return }
        model?.pageLoaded(accountID, failed: false)
        webView.load(URLRequest(url: FakePage.baseURL.appendingPathComponent("unreachable")))
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    // MARK: Links that ask for a new window open in the browser

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if mode == .real, let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    // MARK: Camera and microphone, for voice and video notes, asked only when WhatsApp needs them

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        mode == .real && origin.protocol == "https" && origin.host == "web.whatsapp.com" ? .prompt : .deny
    }
}

/// Keeps WebKit from holding the page alive through its message handler.
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
