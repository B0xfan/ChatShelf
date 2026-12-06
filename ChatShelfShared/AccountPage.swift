#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Combine
import WebKit

/// What a page reports to the app that owns it: the Mac's ShelfModel or the iPhone's PhoneModel.
@MainActor
protocol PageOwner: AnyObject {
    func setUnread(_ count: Int, for id: UUID)
    func setSignedIn(_ signedIn: Bool, for id: UUID)
    func pageNotified(_ notice: WebNotification, from id: UUID)
    func pageLoaded(_ id: UUID, failed: Bool)
}

/// One account's WhatsApp Web page, in its own WebKit data store.
@MainActor
final class AccountPage: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, WKDownloadDelegate {
    let accountID: UUID
    let dataStoreID: UUID
    let webView: WKWebView
    private let mode: RunMode
    private weak var model: PageOwner?
    private var titleWatch: AnyCancellable?
    /// Pages finished loading, counted for the self-test.
    private(set) var loads = 0
    /// Where each download was saved, for the self-test.
    private(set) var savedDownloads: [URL] = []
    private var lastCrash: Date?
    private var fakeName: String
    private var fakeUnread: Int

    init(account: Account, mode: RunMode, model: PageOwner, fakeUnread: Int = 0) {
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
        #if os(iOS)
        // WhatsApp Web is made for a computer: lay it out at computer width and shrink it to the phone's width.
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        configuration.allowsInlineMediaPlayback = true
        // WhatsApp's sign-in page is cut off on the right at phone width, so it gets computer width (shrunk to fit).
        // Once signed in, the page goes back to phone width so the chats read at normal size.
        scripts.addUserScript(WKUserScript(source: Self.computerWidth, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        #endif
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = WebAddress.userAgent
        webView.allowsBackForwardNavigationGestures = false
        webView.pageZoom = account.zoom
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
        guard message.frameInfo.isMainFrame else { return }
        if let report = message.body as? [String: Any], report["type"] as? String == "signin", let signedIn = report["signedIn"] as? Bool {
            model?.setSignedIn(signedIn, for: accountID)
            #if os(iOS)
            webView.evaluateJavaScript("window.chatShelfFit && chatShelfFit('\(signedIn ? Self.phoneWidth : "width=1024")')")
            #endif
        } else if let notice = WebNotification(body: message.body) {
            model?.pageNotified(notice, from: accountID)
        }
    }

    // MARK: Navigation: WhatsApp stays in the window, other links open in the browser

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        // Only WhatsApp's own page may start a download.
        if action.shouldPerformDownload { return (action.sourceFrame as WKFrameInfo?).map { isWhatsApp($0.securityOrigin) } == true ? .download : .cancel }
        guard let url = action.request.url else { return .cancel }
        let mainFrame = action.targetFrame?.isMainFrame ?? true
        if !mainFrame { return .allow }
        if WebAddress.staysInApp(url) || (mode == .test && url.host == FakePage.baseURL.host) {
            return .allow
        }
        if mode == .real, ["http", "https", "mailto", "tel"].contains(url.scheme?.lowercased() ?? "") {
            Self.openOutside(url)
        }
        return .cancel
    }

    /// Anything the page can't show (a document, a zip) is saved instead, but only while WhatsApp's own page is open.
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if response.canShowMIMEType { return .allow }
        // A frame inside the page (a link preview, an embed) may come from any site: never save its files.
        guard response.isForMainFrame else { return .cancel }
        let onWhatsApp = webView.url.map { WebAddress.staysInApp($0) || (mode == .test && $0.host == FakePage.baseURL.host) } ?? false
        return onWhatsApp ? .download : .cancel
    }

    private func isWhatsApp(_ origin: WKSecurityOrigin) -> Bool {
        mode == .real ? origin.protocol == "https" && origin.host == "web.whatsapp.com" : origin.host == FakePage.baseURL.host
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

    /// The page's process crashed: load it again once; if it crashes again within a minute, show Try Again instead of looping.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        defer { lastCrash = Date() }
        if let lastCrash, Date().timeIntervalSince(lastCrash) < 60 {
            model?.pageLoaded(accountID, failed: true)
        } else {
            reload()
        }
    }

    // MARK: Links that ask for a new window open in the browser

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if mode == .real, let url = action.request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            Self.openOutside(url)
        }
        return nil
    }

    #if os(iOS)
    static let phoneWidth = "width=device-width, initial-scale=1"
    private static let computerWidth = """
    (() => {
      let want = 'width=1024';
      const fit = () => {
        const tags = [...document.querySelectorAll('meta[name=viewport]')];
        if (!tags.length) { const tag = document.createElement('meta'); tag.name = 'viewport'; document.head.appendChild(tag); tags.push(tag); }
        // WebKit follows the last tag, so set them all.
        tags.forEach(tag => { if (tag.content !== want) tag.content = want; });
      };
      window.chatShelfFit = (content) => { want = content; fit(); };
      fit();
      new MutationObserver(fit).observe(document.head, { childList: true, subtree: true, attributes: true, attributeFilter: ['content'] });
    })();
    """
    #endif

    /// Opens a link in the person's browser (or Mail, Phone).
    private static func openOutside(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }

    // MARK: Files: the paperclip opens a file picker, and downloads go to the Downloads folder
    // (on iPhone, WebKit shows its own picker, and downloads go to Files › On My iPhone › Chat Shelf)

    #if os(macOS)
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        guard mode == .real else { return nil }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        let response = if let window = webView.window { await panel.beginSheetModal(for: window) } else { panel.runModal() }
        return response == .OK ? panel.urls : nil
    }
    #endif

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        #if os(macOS)
        let realFolder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        #else
        let realFolder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        #endif
        let folder = mode == .real
            ? realFolder
            : FileManager.default.temporaryDirectory.appendingPathComponent("ChatShelf-downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = Self.freeFile(named: suggestedFilename, in: folder, taken: savedDownloads)
        savedDownloads.append(url)
        return url
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        NSLog("Chat Shelf: a download failed: %@", error.localizedDescription)
    }

    /// A name the page suggests, kept inside the folder, with " 2", " 3" added so nothing is overwritten.
    static func freeFile(named suggested: String, in folder: URL, taken: [URL] = []) -> URL {
        let name = (suggested as NSString).lastPathComponent
        let safe = name.isEmpty || name.hasPrefix(".") ? "Download" + name : name
        let base = (safe as NSString).deletingPathExtension, ext = (safe as NSString).pathExtension
        var url = folder.appendingPathComponent(safe)
        var number = 2
        // Also skip names handed to downloads still in progress, which have no file yet.
        while FileManager.default.fileExists(atPath: url.path) || taken.contains(url) {
            url = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)")
            number += 1
        }
        return url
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
