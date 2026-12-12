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
    /// iPhone only: the page switched between the chat list and an open chat.
    func setChatOpen(_ open: Bool, for id: UUID)
    /// iPhone only: the page fell back to computer width because WhatsApp's columns were lost.
    func setWideLayout(_ wide: Bool, for id: UUID)
}

extension PageOwner {
    func setChatOpen(_ open: Bool, for id: UUID) {}
    func setWideLayout(_ wide: Bool, for id: UUID) {}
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
    private var zoom: Double
    #if os(iOS)
    /// WhatsApp Web's text is sized for a computer; once signed in it is drawn this much bigger, closer to the WhatsApp app.
    /// Not on the sign-in page, which is laid out at computer width and would run off the screen.
    static let phoneTextScale = 1.25
    /// Signed in, the text size is the page's own scale: pageZoom would lay the page out at screen width and draw it
    /// wider than the screen. Capped at 2, past which too few points are left for WhatsApp's chat list.
    static func phoneScale(_ zoom: Double) -> Double { min(zoom * phoneTextScale, 2) }
    /// The page's width once signed in: the screen width divided by the scale (no width given, so WebKit works it out).
    /// Minimum and maximum too: after a pinch WebKit keeps the person's scale over a new initial one, so text size changes would stop working.
    static func phoneViewport(_ scale: Double) -> String { "initial-scale=\(scale), minimum-scale=\(scale), maximum-scale=\(scale)" }
    /// The text size the page starts at, so it opens at the account's size, not normal size first.
    static func startSize(_ zoom: Double) -> WKUserScript {
        WKUserScript(source: "window.csPhone = '\(phoneViewport(phoneScale(zoom)))'", injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }
    private var signedIn = false
    /// Points Chat Shelf's title and account bar cover at the top and bottom of the page while the list shows.
    private(set) var cover = (top: 0.0, bottom: 0.0)
    func setCover(top: Double, bottom: Double) {
        guard cover != (top, bottom) else { return }
        cover = (top, bottom)
        sendCover()
    }
    /// In the page's own units, which are points divided by its scale.
    private func sendCover() {
        let scale = Self.phoneScale(zoom)
        webView.evaluateJavaScript("window.chatShelfCover && chatShelfCover(\(cover.top / scale), \(cover.bottom / scale))")
    }
    #endif

    init(account: Account, mode: RunMode, model: PageOwner, fakeUnread: Int = 0) {
        accountID = account.id
        dataStoreID = account.dataStoreID
        self.mode = mode
        self.model = model
        fakeName = account.name
        self.fakeUnread = fakeUnread
        zoom = account.zoom

        let configuration = WKWebViewConfiguration()
        // One store per account, so logins never mix. Test runs use throwaway ids that are deleted afterward.
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: account.dataStoreID)
        let scripts = WKUserContentController()
        scripts.addUserScript(WKUserScript(source: Bridge.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        configuration.userContentController = scripts
        #if os(iOS)
        // No desktop content mode: it keeps the page at least computer width, so phone width ran off the screen.
        // The computer browser name (customUserAgent) is what WhatsApp checks; the sign-in page gets computer width from the script.
        configuration.allowsInlineMediaPlayback = true
        // GIFs are short silent videos that play by themselves; iPhone's default waits for a tap, which left them blank.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // The page starts at the account's text size, not normal size first.
        scripts.addUserScript(Self.startSize(account.zoom))
        scripts.addUserScript(WKUserScript(source: Self.phoneScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        #endif
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = WebAddress.userAgent
        webView.allowsBackForwardNavigationGestures = false
        #if os(iOS)
        webView.pageZoom = 1   // the text size is in the page's scale; the sign-in page sets pageZoom when it shows
        #else
        webView.pageZoom = account.zoom
        #endif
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
        case .test: webView.loadHTMLString(Self.testHTML ?? FakePage.html(name: fakeName, unread: fakeUnread), baseURL: FakePage.baseURL)
        }
    }

    /// Test runs only: a page loaded instead of FakePage, such as the made-up copy of WhatsApp's real page.
    static var testHTML: String?

    /// Opens WhatsApp's chat with a phone number (digits only) at its send?phone= address. The whole page loads again.
    func openChat(phone digits: String) {
        switch mode {
        case .real: webView.load(URLRequest(url: WebAddress.chat(phone: digits)))
        case .test: webView.loadHTMLString(FakePage.html(name: fakeName, unread: fakeUnread, phone: digits), baseURL: FakePage.baseURL)
        }
    }

    func reload() {
        // The fake test page is built from text, so a plain reload would ask the network for its web address. Load it again instead.
        if mode == .test || webView.url == nil { load() } else { webView.reload() }
    }

    func renamed(_ name: String) { fakeName = name }

    func setZoom(_ zoom: Double) {
        #if os(iOS)
        // A changed size also goes into the start script, or the next reload would open at the old size and then jump.
        if zoom != self.zoom {
            let scripts = webView.configuration.userContentController
            let kept = scripts.userScripts.filter { !$0.source.hasPrefix("window.csPhone") }
            scripts.removeAllUserScripts()
            (kept + [Self.startSize(zoom)]).forEach(scripts.addUserScript)
        }
        #endif
        self.zoom = zoom
        #if os(iOS)
        webView.pageZoom = signedIn ? 1 : zoom
        if signedIn { webView.evaluateJavaScript("window.chatShelfPhone && chatShelfPhone(true, '\(Self.phoneViewport(Self.phoneScale(zoom)))')"); sendCover() }
        #else
        webView.pageZoom = zoom
        #endif
    }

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
            self.signedIn = signedIn
            setZoom(zoom)
            if !signedIn { webView.evaluateJavaScript("window.chatShelfPhone && chatShelfPhone(false)") }
            #endif
        } else if let report = message.body as? [String: Any], report["type"] as? String == "view", let open = report["chat"] as? Bool {
            model?.setChatOpen(open, for: accountID)
        } else if let report = message.body as? [String: Any], report["type"] as? String == "layout", let wide = report["wide"] as? Bool {
            model?.setWideLayout(wide, for: accountID)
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

    #if os(iOS)
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        Diary.note("\(fakeName): page loading")
    }
    #endif

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        #if os(iOS)
        Diary.note("\(fakeName): page loaded")
        #endif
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
        #if os(iOS)
        Diary.note("\(fakeName): page failed \(error.domain) \(error.code)")
        #endif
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
        #if os(iOS)
        Diary.note("\(fakeName): page process ended")
        #endif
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
    /// Sizes and structure of WhatsApp's page (no chat text), for checking the phone layout against the real page.
    func layoutReport() async -> String {
        let script = #"""
        (() => {
          // Taps on the page from now on (what kind, on which element, whether a chat is open), for the one-tap check.
          if (!window.csTaps) {
            window.csTaps = [];
            const t0 = Date.now();
            for (const type of ['touchstart', 'touchend', 'mouseover', 'mousedown', 'mouseup', 'click'])
              document.addEventListener(type, e => {
                const el = e.target.closest ? e.target : e.target.parentElement;
                csTaps.push([Date.now() - t0, type, el ? el.tagName.toLowerCase() + (el.getAttribute('role') ? '[' + el.getAttribute('role') + ']' : '') : '?',
                  e.isTrusted ? 'real' : 'script', document.getElementById('main') ? 'main' : '-', document.documentElement.className.includes('cs-chat') ? 'chat' : 'list',
                  e.defaultPrevented ? 'stopped' : ''].join(' '));
                if (csTaps.length > 60) csTaps.shift();
                // A second after each tap: the row's boxes with Chat Shelf's marks and how much they hold (no text), to see where WhatsApp opened something.
                if (type === 'click') setTimeout(() => { const row = document.querySelector('[data-cs-row]');
                  csTaps.push('after: ' + (row ? [...row.children].map(c => c.tagName.toLowerCase() + [...c.attributes].filter(a => a.name.startsWith('data-cs')).map(a => '{' + a.name.slice(8) + '}').join('')
                    + ' kids:' + c.querySelectorAll('*').length + ' text:' + c.textContent.trim().length).join(' | ') : 'no row')); }, 1000);
              }, true);
          }
          const box = e => { const r = e.getBoundingClientRect(), s = getComputedStyle(e);
            const name = e.tagName.toLowerCase() + (e.id ? '#' + e.id : '') + (e.getAttribute('role') ? '[' + e.getAttribute('role') + ']' : '')
              + [...e.attributes].filter(a => a.name.startsWith('data-cs')).map(a => '{' + a.name.slice(8) + '}').join('');
            return [name, 'x' + Math.round(r.left), 'y' + Math.round(r.top), 'w' + Math.round(r.width), 'h' + Math.round(r.height), s.display, 'width:' + s.width, 'min:' + s.minWidth, 'max:' + s.maxWidth, 'font:' + s.fontSize, 'pad:' + s.paddingLeft + '/' + s.paddingRight, 'mar:' + s.marginLeft + '/' + s.marginRight,
              s.visibility !== 'visible' ? s.visibility : '', s.opacity !== '1' ? 'op:' + s.opacity : '', s.position !== 'static' ? s.position : '', s.overflow !== 'visible' ? 'clip:' + s.overflow : ''].join(' '); };
          const main = document.getElementById('main');
          const under = (top, depth) => !top || depth < 0 ? [] : [...top.children].flatMap(c => [' '.repeat(5 - depth) + box(c) + ' text:' + (c.children.length ? '' : c.textContent.length)].concat(under(c, depth - 1)));
          const media = main ? [...main.querySelectorAll('img, video, canvas')].filter(m => m.getBoundingClientRect().width > 60 || m.tagName !== 'IMG').slice(-6).map(m =>
            [box(m), 'src:' + (m.currentSrc || m.src || '').split(':')[0], 'natural:' + (m.naturalWidth ?? m.videoWidth ?? m.width), 'ready:' + (m.complete ?? m.readyState),
             m.tagName === 'VIDEO' ? 'paused:' + m.paused + ' net:' + m.networkState + ' err:' + (m.error && m.error.code) + ' auto:' + m.autoplay + ' muted:' + m.muted + ' inline:' + m.playsInline : '',
             'top:' + (() => { const r = m.getBoundingClientRect(); if (r.bottom < 0 || r.top > innerHeight || !r.width) return 'off'; const t = document.elementFromPoint(r.left + r.width / 2, r.top + Math.min(r.height / 2, 40)); return t === m ? 'self' : t ? box(t) : 'none'; })(),
             'bg:' + [m.parentElement, m.parentElement && m.parentElement.parentElement].map(a => a ? getComputedStyle(a).backgroundImage.slice(0, 8) : '').join(','),
             '\n   up: ' + [1, 2, 3, 4, 5].map(i => { let a = m; for (let k = 0; k < i && a; k++) a = a.parentElement; return a ? box(a) : ''; }).join('\n       ')].join(' ')) : [];
          const rowOf = (sel) => { const out = []; for (let n = main && main.querySelector(sel); n && n !== main; n = n.parentElement) out.push(box(n)); return out; };
          const side = document.getElementById('main') || document.getElementById('pane-side');
          const chain = [];
          for (let n = side; n && n.parentElement; n = n.parentElement)
            chain.push(box(n) + '\n    beside: ' + [...n.parentElement.children].filter(c => c !== n).map(box).join('\n            '));
          const wide = [...document.querySelectorAll('body *')].filter(e => { const r = e.getBoundingClientRect(); return r.width > 0 && r.right > innerWidth + 2; });
          const title = side && side.querySelector('span[title]');
          // John could not open Archived: where it sits, and the row's columns with Chat Shelf's marks.
          const arch = [...document.querySelectorAll('body *')].find(e => !e.children.length && /^(archived|archivados?)$/i.test(e.textContent.trim()));
          const archChain = []; for (let n = arch; n && n !== document.documentElement; n = n.parentElement) archChain.push(box(n));
          const archAt = arch ? (() => { const r = arch.getBoundingClientRect(), t = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2); return t === arch || arch.contains(t) ? 'self' : t ? box(t) : 'none'; })() : null;
          const columns = document.querySelector('[data-cs-row]') ? [...document.querySelector('[data-cs-row]').children].map(c => box(c) + ' kids:' + c.childElementCount + ' text:' + c.textContent.trim().length) : [];
          return JSON.stringify({ innerWidth, screen: screen.width, scale: visualViewport ? visualViewport.scale : null,
            pageWidth: document.documentElement.scrollWidth, viewport: [...document.querySelectorAll('meta[name=viewport]')].map(m => m.content),
            classes: document.documentElement.className, platform: navigator.platform, signedIn: !!side,
            nameFont: title ? getComputedStyle(title).fontSize : null, taps: window.csTaps, archChain, archAt, columns, tooWide: wide.length, tooWideFirst: wide.slice(0, 25).map(box), chain,
            header: under(main && main.querySelector('header'), 4), media, rowOut: rowOf('[data-id^="true_"]'), rowIn: rowOf('[data-id^="false_"]'),
            lastRows: main ? [...main.querySelectorAll('[role=row]')].slice(-2).map(r => under(r, 5)) : [],
            icons: main ? [...main.querySelectorAll('header [data-icon]')].map(i => i.getAttribute('data-icon')) : [] }, null, 1);
        })()
        """#
        return (try? await webView.evaluateJavaScript(script)) as? String ?? "no report"
    }

    /// WhatsApp's sign-in page is cut off at phone width, so it gets computer width (shrunk to fit). Once signed in,
    /// the page goes back to phone width and is rearranged like the WhatsApp app: the chat list fills the screen,
    /// an open chat fills it with a back button. WhatsApp only makes this page for computers, so the two columns are
    /// found by where they sit, not by WhatsApp's changing class names.
    private static let phoneScript = #"""
    (() => {
      // Phone width at the account's text size while loading; the sign-in page switches to computer width.
      let phone = window.csPhone || '\#(phoneViewport(1))', want = phone, on = false, onAt = 0, view = 'list', row = null, lastMain = null, lastKey = '', queued = false;
      const html = document.documentElement;
      // Computer width, shrunk to fit and kept there: tapping a box on the sign-in page zoomed it in, and it stayed zoomed (John).
      // The screen's width as it is turned now (iPhone's screen.width is always the upright width).
      const desk = () => 'width=1024, maximum-scale=' + Math.ceil((matchMedia('(orientation: landscape)').matches ? Math.max : Math.min)(screen.width, screen.height) / 1024 * 1000) / 1000;
      const send = (m) => { try { window.webkit.messageHandlers.chatShelf.postMessage(m); } catch (e) {} };
      // Whether Chat Shelf was told a chat is open (its title and account bar then go).
      let told = false;
      const tell = (chat) => { if (chat !== told) { told = chat; send({ type: 'view', chat }); } };
      // Whether the page shows at computer width because the columns were lost: Chat Shelf's title and bar then stop floating over it.
      let toldWide = null, lostAt = 0;   // a reloaded page tells it afresh
      const tellWide = (wide) => { if (wide !== toldWide) { toldWide = wide; send({ type: 'layout', wide }); } };
      window.chatShelfCover = (top, bottom) => { html.style.setProperty('--cs-top', top + 'px'); html.style.setProperty('--cs-bottom', bottom + 'px'); };
      const fit = () => {
        const tags = [...document.querySelectorAll('meta[name=viewport]')];
        if (!tags.length) { const tag = document.createElement('meta'); tag.name = 'viewport'; document.head.appendChild(tag); tags.push(tag); }
        // WebKit follows the last tag, so set them all.
        tags.forEach(tag => { if (tag.content !== want) tag.content = want; });
      };
      addEventListener('resize', () => { if (want.startsWith('width=1024') && want !== desk()) { want = desk(); fit(); } });
      const style = document.createElement('style');
      style.textContent = `
        html.cs-one, html.cs-one body, html.cs-one [data-cs-up] { min-width: 0 !important; }
        /* Measured on John's phone: the open chat sat 64 points left (cut off left, empty strip right) because its row, which only
           hides what sticks out, had been scrolled sideways. Clipped instead, it cannot be scrolled at all. */
        html.cs-one [data-cs-row] { display: block !important; width: 100% !important; min-width: 0 !important; position: relative !important;
          overflow: clip !important; }
        html.cs-one [data-cs-hide], html.cs-one [data-cs-ad] { display: none !important; }
        /* The side not shown keeps its size, so WhatsApp can scroll a chat to its newest message while it opens. */
        html.cs-one [data-cs-off] { position: absolute !important; inset: 0 !important; width: 100% !important; height: 100% !important; max-width: none !important;
          min-width: 0 !important; transform: none !important; visibility: hidden !important; pointer-events: none !important; z-index: 0 !important; }
        /* WhatsApp's own styles can turn these back on inside it, so they are switched off all the way down. */
        html.cs-one [data-cs-off] * { visibility: hidden !important; pointer-events: none !important; }
        /* Blank while the columns are searched for at computer width, instead of a tiny page for a moment. */
        html.cs-search body { opacity: 0 !important; }
        html.cs-one [data-cs-pane] { width: 100% !important; max-width: none !important; min-width: 0 !important; height: 100% !important;
          flex: none !important; position: relative !important; inset: auto !important; transform: none !important; z-index: 1 !important; }
        /* The screen being left, while the next one slides over it (under) or it slides off the next one (over). */
        html.cs-one [data-cs-pane][data-cs-leave] { position: absolute !important; inset: 0 !important; pointer-events: none !important; }
        html.cs-one [data-cs-pane][data-cs-leave=under] { z-index: 0 !important; }
        html.cs-one [data-cs-pane][data-cs-leave=over] { z-index: 2 !important; }
        /* At computer width the drawer sits right of WhatsApp's icon strip (64 in) and at most 45% wide. */
        html.cs-one [data-cs-drawer] > div, html.cs-one [data-cs-drawer] [data-cs-fill] { margin-left: 0 !important; margin-right: 0 !important; width: 100% !important; max-width: none !important; min-width: 0 !important; }
        html.cs-one [data-cs-drawer] [data-cs-fill=row] { flex: 0 0 100% !important; }
        /* Chat Shelf's title and account bar float over the list and its drawers: room is left for them, so the page keeps one size. */
        html.cs-one [data-cs-list], html.cs-one [data-cs-drawer] { box-sizing: border-box !important; padding-top: var(--cs-top, 0px) !important;
          padding-bottom: var(--cs-bottom, 0px) !important; }
        /* WhatsApp's notices show along the bottom over every screen, above Chat Shelf's account bar while it shows. */
        html.cs-one [data-cs-row] > #wds-toast-container { position: absolute !important; inset: auto 0 0 0 !important; margin: 0 !important;
          width: auto !important; max-width: none !important; height: auto !important; z-index: 3 !important; pointer-events: none !important; }
        html.cs-one [data-cs-row] > #wds-toast-container > * { pointer-events: auto !important; }
        html.cs-one:not(.cs-chat) [data-cs-row] > #wds-toast-container { translate: 0 calc(-1 * var(--cs-bottom, 0px)) !important; }
        html.cs-one #pane-side [data-cs-name] { font-weight: 600 !important; }
        /* Measured on John's phone: each message row kept WhatsApp's computer gutters (62 points left, 57 right, 233 of 352 left for
           the message) and a GIF's 336-wide box ran off the screen. Gutters as in the WhatsApp app (room for the bubble's tail);
           a box holding a photo, GIF or video is never wider than its row (text bubbles and emoji keep WhatsApp's own limits). */
        html.cs-one #main [role=row] > div > div > div > div { padding-left: 14px !important; padding-right: 14px !important; }
        /* John's screenshot of the WhatsApp app: a message, GIFs included, is at most about three quarters (76%) of the screen wide. */
        html.cs-one #main [role=row] > div > div > div > div > * { max-width: 76vw !important; }
        html.cs-one #main [role=row] :is(:has(img[src^="blob:"], video), img, video):not([role=row] > div > div > div > div > *) { max-width: 100% !important; }
        html.cs-one #main [role=row] :is(img[src^="blob:"], video) { object-fit: cover; }
        /* iPhone's own font, as in the WhatsApp app (WhatsApp Web asks for Segoe UI or Helvetica). Code keeps its fixed-width font. */
        html.cs-one body, html.cs-one body *:not(code):not(pre) { font-family: -apple-system, system-ui, sans-serif !important; }
        /* John's screenshot of the WhatsApp app: no white bar, glass buttons on the chat's own colour: a round Back, a small photo
           and the name in bold, and video and call together in one pill (the menu goes; its choices are in contact info).
           The bar stays above the messages rather than over them, so it never covers the first message or the date. */
        html.cs-one #main header { padding-left: var(--cs-back, 56px) !important; background: #f4f1ec !important; box-shadow: none !important; border: 0 !important; }
        html.cs-one #main header::before, html.cs-one #main header::after { display: none !important; }
        html.cs-one #main header > div:first-child > div:first-child, html.cs-one #main header > div:first-child > div:first-child * {
          width: 32px !important; height: 32px !important; min-width: 0 !important; }
        html.cs-one #main header > div:first-child > div:first-child { padding-right: 8px !important; }
        /* The name: John's 8:28 screenshot showed it plain, so WhatsApp's name has no title here; the first line of text is the name. */
        html.cs-one #main header > div:first-child span[title], html.cs-one #main header > div:first-child > div:last-child > div:first-child,
          html.cs-one #main header > div:first-child > div:last-child > div:first-child * { font-weight: 600 !important; }
        /* The pill's shadow was cut into a box by the space around it. */
        html.cs-one #main header > div:last-child { overflow: visible !important; }
        html.cs-one #main header > div:last-child > div { padding: 0 4px !important; border-radius: 999px !important; }
        /* Out of sight but kept in place: closing a chat may still need its menu, which opens where the button is. */
        html.cs-one #main header > div:last-child > div > div:last-child { position: absolute !important; right: 0 !important; opacity: 0 !important; pointer-events: none !important; }
        html.cs-one #main header > div:last-child > div, #cs-back { background: rgba(255,255,255,.6) !important; border: 1px solid rgba(255,255,255,.7) !important;
          -webkit-backdrop-filter: blur(14px) saturate(1.8); backdrop-filter: blur(14px) saturate(1.8); box-shadow: 0 2px 10px rgba(0,0,0,.08) !important; }
        @media (prefers-color-scheme: dark) { html.cs-one #main header { background: #0b141a !important; }
          html.cs-one #main header > div:last-child > div, #cs-back {
          background: rgba(32,44,51,.6) !important; border-color: rgba(255,255,255,.12) !important; color: #e9edef !important; } }
        /* Measured on John's phone: the four buttons took 216 of 292 points and the name got none. Like the WhatsApp app,
           the name takes the room left; Search goes (in the app it is under contact info) and the buttons sit closer. */
        html.cs-one #main header > div:first-child, html.cs-one #main header > div:first-child > div:last-child {
          flex: 1 1 0 !important; min-width: 0 !important; width: auto !important; }
        html.cs-one #main header > div:last-child > div > div { margin-left: 2px !important; }
        html.cs-one #main header > div:last-child > div > div:has([data-icon*="search"], [aria-label="Search"], [aria-label="Buscar"]) { display: none !important; }
        /* John's screenshot of a WhatsApp Business chat: its shop and labels buttons left the name no room at all. Only video and call
           stay, as in the app (the menu stays hidden in place); a bar where neither is found keeps all its buttons. */
        html.cs-one #main header > div:last-child > div:has(:is([data-icon*="video"], [data-icon*="call"], [aria-label*="call" i], [aria-label*="llamada" i]))
          > div:not(:last-child):not(:has([data-icon*="video"], [data-icon*="call"], [aria-label*="call" i], [aria-label*="llamada" i])) { display: none !important; }
        #cs-back { display: none; position: fixed; left: 8px; top: 8px; z-index: 2147483647; height: 38px; min-width: 38px; padding: 0 7px;
          border-radius: 19px; color: #000; align-items: center; justify-content: center; gap: 2px; font: 600 17px -apple-system, system-ui, sans-serif; }
        #cs-back span:empty { display: none; }
        #cs-back:has(span:not(:empty)) { padding-right: 12px; }
        html.cs-one.cs-chat:not(.cs-panel) #cs-back { display: flex; }
      `;
      const back = document.createElement('button');
      back.id = 'cs-back';
      back.innerHTML = '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M15 18l-6-6 6-6"/></svg><span></span>';
      back.addEventListener('click', (e) => { e.preventDefault(); e.stopPropagation(); closeChat(); });

      // The row holding the chat list and the chat (or WhatsApp's welcome panel) side by side: the lowest box that
      // holds both the list and whatever is on the right half of the screen.
      const find = () => {
        const side = document.getElementById('pane-side');
        if (!side) return null;
        if (row && row.isConnected && row.contains(side)) return row;
        // Searched at computer width only (the page goes back to it while searching), where the right column is on screen.
        const other = document.getElementById('main') || (innerWidth >= 700 ? document.elementFromPoint(innerWidth * 0.8, innerHeight / 2) : null);
        if (!other || other.contains(side) || side.contains(other)) return null;
        let found = side.parentElement;
        while (found && !found.contains(other)) found = found.parentElement;
        if (!found || found === document.body || found === html) return null;
        row = found;
        row.setAttribute('data-cs-row', '');
        for (let n = row; n && n !== html; n = n.parentElement) {
          if (n !== row) n.setAttribute('data-cs-up', '');
          // WhatsApp's narrow strip of icons down the left side (Chats, Status, Settings) has no place on the phone.
          for (const s of n.parentElement ? n.parentElement.children : []) {
            const r = s.getBoundingClientRect();
            if (s !== n && r.width > 0 && r.width < 120 && r.height > innerHeight * 0.6) s.setAttribute('data-cs-hide', '');
          }
        }
        return row;
      };
      // Measured on John's phone (2026-12-08 layout report): WhatsApp's notices ("Chat archived · Undo") sit in a layer of their own in
      // the row, next to the screens. It is not a screen, so it is never hidden or shown full screen with them.
      const isNotices = (c) => c.id === 'wds-toast-container';
      const paneOf = (el) => { while (el && el.parentElement !== row) el = el.parentElement; return el; };
      // Measured on John's phone: Archived (like Starred) opens in a box before the list's. It holds something only while open;
      // WhatsApp's own back arrow in it empties it again.
      const drawerOf = () => { const kids = [...row.children], list = kids.indexOf(paneOf(document.getElementById('pane-side')));
        return list < 0 ? null : kids.slice(0, list).find(c => c.tagName !== 'HEADER' && c.textContent.trim()); };

      const mark = () => {
        const side = document.getElementById('pane-side'), main = document.getElementById('main');
        // Phone width only once the columns are found; until then the page stays at computer width and is searched again.
        const found = find();
        if (found) onAt = 0;   // blank only for the first search after sign-in
        const width = found ? phone : desk();
        // Only briefly: if the search fails the page shows at computer width rather than staying blank.
        html.classList.toggle('cs-search', on && !found && Date.now() - onAt < 3000);
        if (want !== width) { want = width; fit(); }
        // Not while the page is still blank for the first search, nor for a moment's loss while WhatsApp rebuilds its page
        // (found again at computer width within a tenth of a second): only once the columns stay lost for a second.
        if (found || !on) lostAt = 0; else if (!lostAt) { lostAt = Date.now(); setTimeout(() => { if (on) mark(); }, 1100); }
        tellWide(!!lostAt && Date.now() - lostAt >= 1000 && !html.classList.contains('cs-search'));
        if (view === 'chat' && !main) { setView('list'); return; }
        // At computer width nothing slides, so an opened chat is told at once.
        if (!found) { tell(view === 'chat'); return; }
        const list = paneOf(side), chat = view === 'chat' ? paneOf(main) : null;
        // A panel WhatsApp opens beside the chat (contact info, search, media) shows full screen; its own close button ends it.
        const panel = chat && [...row.children].slice([...row.children].indexOf(chat) + 1).find(c => !isNotices(c) && c.childElementCount && c.textContent.trim());
        html.classList.toggle('cs-panel', !!panel);
        // An open drawer shows full screen.
        const drawer = !chat && drawerOf();
        // John's 2026-12-08 screenshot: Archived still drew half wide, held narrow by boxes deeper inside. On the way down to the
        // list, the biggest box that still holds chat rows is stretched at each level (never a row itself: its photo would stretch).
        const area = (e) => { const r = e.getBoundingClientRect(); return r.width * r.height; };
        for (let n = drawer, depth = 0; n && depth < 15; depth++) {
          n = [...n.children].filter(c => area(c) && c.querySelector('[role=row], [role=listitem]')).reduce((a, b) => (!a || area(b) > area(a) ? b : a), null);
          if (!n) break;
          const box = getComputedStyle(n.parentElement), fill = box.display.includes('flex') && box.flexDirection.startsWith('row') ? 'row' : '';
          if (n.getAttribute('data-cs-fill') !== fill) n.setAttribute('data-cs-fill', fill);
          if (n.matches('[role=grid], [role=list]')) break;
        }
        const keep = panel || chat || drawer || list;
        if (list && !list.hasAttribute('data-cs-list')) list.setAttribute('data-cs-list', '');
        if (keep !== shown) slide(keep);
        if (view === 'chat' && !moves.length) tell(true);
        // Marks are only written when missing: WhatsApp's page changes many times a second.
        for (const c of row.children) {
          if (isNotices(c)) continue;
          const [add, drop] = c === keep || c === leaving ? ['data-cs-pane', 'data-cs-off'] : ['data-cs-off', 'data-cs-pane'];
          if (!c.hasAttribute(add)) c.setAttribute(add, '');
          if (c.hasAttribute(drop)) c.removeAttribute(drop);
          // A drawer sliding away under a chat keeps its full-screen layout until it is gone.
          const isDrawer = c === drawer || (c === leaving && c.hasAttribute('data-cs-drawer'));
          if (isDrawer !== c.hasAttribute('data-cs-drawer')) c.toggleAttribute('data-cs-drawer', isDrawer);
        }
        // WhatsApp's own top bar over the list; Chat Shelf's buttons take its place. Drawers keep theirs.
        for (let n = side; n && n !== list && n.parentElement; n = n.parentElement) {
          for (const s of n.parentElement.children) if (s !== n && s.tagName === 'HEADER' && !s.hasAttribute('data-cs-hide')) s.setAttribute('data-cs-hide', '');
        }
        // Chat names in bold, like the WhatsApp app: the first titled text in each row (the last message comes after it).
        if (view !== 'chat') {
          for (const item of side.querySelectorAll('[role=listitem], [role=row]')) {
            const name = item.querySelector('span[title]');
            if (name && !name.hasAttribute('data-cs-name')) name.setAttribute('data-cs-name', '');
          }
          return;
        }
        // Measured on John's phone: a GIF is a silent video WhatsApp Web leaves paused until tapped, and a never-started video shows white.
        // Like the WhatsApp app, GIFs play by themselves and loop. Started once per video, so one paused by a tap stays paused.
        for (const v of main ? main.querySelectorAll('[role=row] video:not([data-cs-play])') : []) {
          if (!v.muted) continue;
          v.setAttribute('data-cs-play', '');
          v.loop = v.autoplay = true;   // autoplay also covers WhatsApp swapping the video's source later
          v.play().catch(() => {});
          // A silent video note the user turns the sound on for plays once, not on repeat.
          v.addEventListener('volumechange', () => { if (!v.muted) v.loop = v.autoplay = false; });
          // A tap on the GIF is the user's: after it WhatsApp decides, and a later source swap does not restart it.
          v.closest('[role=row]').addEventListener('click', () => { v.autoplay = false; }, { once: true });
        }
        const unread = /^\((\d+)\)/.exec(document.title);
        // Only written when it changes: writing the button's text is itself a page change, which would call this again.
        const count = unread ? unread[1] : '';
        if (back.lastChild.textContent !== count) back.lastChild.textContent = count;
        const room = back.offsetWidth ? back.offsetWidth + 18 + 'px' : '';
        if (room && html.style.getPropertyValue('--cs-back') !== room) html.style.setProperty('--cs-back', room);
        back.setAttribute('aria-label', count ? `Back to chats, ${count} unread` : 'Back to chats');
        const header = main && main.querySelector('header');
        const r = header && header.getBoundingClientRect();
        back.style.top = Math.max(6, r ? r.top + (r.height - back.offsetHeight) / 2 : 8) + 'px';
      };
      // John: switching was "very sharp". Like an iPhone app, the next screen slides in from the right over the last one,
      // which moves a little left; going back reverses it. Held at the end until the marks are swapped, so nothing flashes.
      let shown = null, leaving = null, moves = [];
      const slideMs = 350;
      const slide = (to) => {
        const from = shown;
        shown = to;
        // Turned around mid-slide: the same slide runs back from where it is, instead of both screens jumping.
        if (to === leaving && moves.length) {
          const flip = leaving.getAttribute('data-cs-leave') === 'under' ? 'over' : 'under';
          leaving.removeAttribute('data-cs-leave');
          leaving = from;
          from.setAttribute('data-cs-leave', flip);
          moves.forEach(a => a.reverse());
          // Back, then another chat before the list had slid in: that chat is now coming in, so the title and bar go.
          if (view === 'chat') tell(true);
          return;
        }
        moves.forEach(a => a.cancel()); moves = [];
        if (leaving) { leaving.removeAttribute('data-cs-leave'); leaving = null; }
        // A closed side panel WhatsApp has emptied has nothing to show sliding off.
        if (!from || from.parentElement !== row || !from.textContent.trim() || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
        // The list counts as the first screen, so a drawer before it in the row still slides in like the next screen.
        const kids = [...row.children], list = paneOf(document.getElementById('pane-side')), at = c => c === list ? -1 : kids.indexOf(c), ahead = at(to) > at(from);
        leaving = from;
        from.setAttribute('data-cs-leave', ahead ? 'under' : 'over');
        const timing = { duration: slideMs, easing: 'cubic-bezier(0.32, 0.72, 0, 1)', fill: 'forwards' };
        const [top, low] = ahead ? [to, from] : [from, to];
        moves = [top.animate({ translate: ahead ? ['100% 0', '0 0'] : ['0 0', '100% 0'] }, timing),
                 low.animate({ translate: ahead ? ['0 0', '-30% 0'] : ['-30% 0', '0 0'] }, timing)];
        if (ahead && to === paneOf(document.getElementById('main'))) moves.push(back.animate({ opacity: [0, 1] }, timing));
        // John: still choppy, then "loading messages is still choppy". Held at its first frame (the chat still off the screen)
        // until it has been drawn: two frames, and for a chat being opened until its message rows are in and unchanged for 3 frames,
        // so WhatsApp draws the messages before the chat slides in. At most 400 ms, on a timer too (a page off screen gets no frames).
        const these = moves, opening = ahead && to === paneOf(document.getElementById('main')), rows = to.querySelectorAll.bind(to, '[role=row]');
        these.forEach(a => a.pause());
        // Chat Shelf's title and bar fade as the chat starts to slide in, not while it still waits off the screen.
        const start = () => { if (moves === these) { these.forEach(a => a.playState === 'paused' && a.play()); if (opening && view === 'chat') tell(true); } };
        const limit = setTimeout(start, 400);
        let count = -1, still = 0, frames = 0;
        const go = () => {
          if (moves !== these || these[0].playState !== 'paused') return clearTimeout(limit);   // replaced, turned around or timed out
          const n = opening ? rows().length : 0;
          still = n === count ? still + 1 : 0;
          count = n;
          if (++frames < 2 || (opening && (!n || still < 3))) { requestAnimationFrame(go); return; }
          clearTimeout(limit);
          start();
        };
        requestAnimationFrame(go);
        moves[0].onfinish = () => {
          const done = moves;
          moves = [];
          leaving.removeAttribute('data-cs-leave');
          leaving = null;
          mark();
          done.forEach(a => a.cancel());
        };
      };
      const setView = (next) => {
        const changed = next !== view;
        view = next;
        html.classList.toggle('cs-chat', view === 'chat');
        mark();
        // A chat being opened is told once it slides in (mark and slide).
        if (changed && view === 'list') tell(false);
      };
      const chatKey = (main) => {
        const name = main && main.querySelector('header span[title], header span[dir="auto"]');
        return name ? (name.getAttribute('title') || name.textContent || '').trim() : '';
      };
      // Escape is WhatsApp's own way to close a chat, so it stops counting new messages there as read.
      let closedAt = 0, closing = 0;
      const closeChat = () => {
        closedAt = Date.now();
        if (document.activeElement && document.activeElement.blur) document.activeElement.blur();
        lastMain = document.getElementById('main'); lastKey = chatKey(lastMain);
        setView('list');
        // After the slide, so the chat leaving the screen still shows its messages, not WhatsApp's empty panel.
        // Not if another chat was opened in the meantime.
        clearTimeout(closing);
        const asked = Date.now();
        const shut = () => {
          if (view !== 'list') return;
          // Still sliding (its start waits for the next screen to be drawn): not until the chat is off the screen.
          // Not forever: a page off screen may never finish its slide, and the chat must still be closed.
          if (moves.length && Date.now() - asked < 750) { closing = setTimeout(shut, 50); return; }
          // Escape would also shut an open drawer (a chat opened from Archived goes back to Archived), so then only the menu below.
          if (!drawerOf()) document.body.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', code: 'Escape', keyCode: 27, which: 27, bubbles: true, cancelable: true }));
          // If WhatsApp ignored Escape, its chat menu has Close chat.
          setTimeout(() => {
            const icon = document.getElementById('main') && document.querySelector('#main header [data-icon="menu"], #main header [aria-label="Menu"], #main header [title="Menu"]');
            const menu = icon && (icon.closest('button, [role=button]') || icon);
            if (!menu || view !== 'list') return;
            menu.click();
            setTimeout(() => {
              const item = [...document.querySelectorAll('[role=application] li, [role=menuitem], li[role=button]')]
                .find(e => /^(close chat|cerrar chat)$/i.test(e.textContent.trim()));
              (item || menu).click();   // no Close chat: shut the menu again
            }, 250);
          }, 300);
        };
        closing = setTimeout(shut, moves.length ? slideMs : 0);
      };
      // John, 2026-12-09: a small "Get WhatsApp for Mac" pop-out showed at the bottom as a chat opened. It has no place in an
      // iPhone app, so the smallest box around that offer goes. Only looked for around the columns, in the list's column outside
      // the chats, and in the welcome panel while no chat is open: never in a chat, the list, a drawer or a side panel.
      const offerText = /\b(for|para)\s+mac/i;
      const offer = ".//text()[contains(translate(., 'ABCDEFGHIJKLMNOPQRSTUVWXYZ\u00a0', 'abcdefghijklmnopqrstuvwxyz '), 'for mac')" +
        " or contains(translate(., 'ABCDEFGHIJKLMNOPQRSTUVWXYZ\u00a0', 'abcdefghijklmnopqrstuvwxyz '), 'para mac')]" +
        // People's own words (a photo's caption, a search result) are never an offer.
        "[not(ancestor::*[contains(@class, 'selectable-text') or contains(@class, 'copyable-text')])]";
      const small = (e) => e && e !== document.body && e !== row && e.parentElement !== row && e.textContent.length < 160
        && !e.querySelector('#main, #pane-side, [data-cs-row]');
      // A hidden box keeps the words it held: once it holds anything else (WhatsApp reuses a toast's box) it shows again.
      const unhide = () => { for (const e of document.querySelectorAll('[data-cs-ad]')) if (!small(e) || e.textContent !== e.getAttribute('data-cs-ad')) e.removeAttribute('data-cs-ad'); };
      const hideOffers = () => {
        // WhatsApp reuses boxes (a toast's, a row's): one no longer holding the offer shows again, even while the columns are lost.
        unhide();
        if (!row || !row.isConnected) return;
        const main = document.getElementById('main');
        for (let n = document.getElementById('pane-side'); n && n.parentElement && n !== document.body; n = n.parentElement) {
          const kids = [...n.parentElement.children];
          for (const s of n.parentElement === row ? (main ? [] : kids.slice(kids.indexOf(n) + 1)) : kids) {
            if (s === n || s.hasAttribute('data-cs-ad') || s.hasAttribute('data-cs-hide')) continue;
            const found = document.evaluate(offer, s, null, XPathResult.ORDERED_NODE_SNAPSHOT_TYPE, null);
            for (let i = 0; i < found.snapshotLength; i++) {
              let box = found.snapshotItem(i).parentElement;
              while (small(box) && !/WhatsApp/i.test(box.textContent)) box = box.parentElement;
              // Grown up to the offer's own button, then through boxes holding nothing else: John, 2026-12-09, its blank frame left
              // behind still took room and pushed the screen up. A layer WhatsApp shares with other notices holds their words too, so it stays.
              while (small(box) && small(box.parentElement) && (!box.querySelector('button, [role=button], a') || (box.parentElement.childElementCount === 1 && box.parentElement.textContent === box.textContent))) box = box.parentElement;
              if (small(box) && /WhatsApp/i.test(box.textContent) && !box.hasAttribute('data-cs-ad')) box.setAttribute('data-cs-ad', box.textContent);
            }
          }
        }
      };
      const tick = () => {
        queued = false;
        if (!on || document.hidden) return;
        const main = document.getElementById('main'), key = chatKey(main);
        // A chat was opened: from the list, a search or a new chat.
        if (main && key && (main !== lastMain || key !== lastKey)) setView('chat'); else mark();
        hideOffers();
        lastMain = main; lastKey = key;
      };

      window.chatShelfPhone = (signedIn, viewport) => {
        phone = viewport || phone;
        if (signedIn && !on) {
          find();   // usually fails at phone width; mark() then goes back to computer width and searches again
          on = true;
          onAt = Date.now();
          setTimeout(() => { if (on) mark(); }, 3100);
          lastMain = document.getElementById('main'); lastKey = chatKey(lastMain);
          html.classList.add('cs-one');
          if (!style.isConnected) document.head.appendChild(style);
          if (!back.isConnected) document.body.appendChild(back);
          setView('list');
        } else if (!signedIn && on) {
          on = false;
          html.classList.remove('cs-one', 'cs-chat', 'cs-panel', 'cs-search');
          if (view !== 'list') { view = 'list'; tell(false); }
          tellWide(false);
        }
        want = signedIn && row ? phone : desk();
        fit();
      };
      // Chat Shelf's New chat button: WhatsApp's own, which sits in the hidden top bar.
      window.chatShelfNewChat = () => {
        const icon = document.querySelector('[data-icon^="new-chat"], [aria-label="New chat"], [title="New chat"], [aria-label="Nuevo chat"], [title="Nuevo chat"]');
        const button = icon && (icon.closest('button, [role=button]') || icon);
        if (!button) return false;
        clearTimeout(closing);   // a chat still sliding away stays open rather than the Escape shutting the new chat drawer
        setView('list');
        button.click();
        return true;
      };
      // iPhone can spend the first tap on a chat as a mouse hover (WhatsApp changes the row on hover), so a chat took two taps.
      // The list's buttons too: John could not open Archived.
      // A short tap on a chat is passed on as a click straight away instead. A tap that stops a scrolling list opens nothing.
      let touch = null, scrolled = 0;
      // Any scroll, as drawers and panels scroll on their own too.
      document.addEventListener('scroll', () => { scrolled = Date.now(); }, { capture: true, passive: true });
      document.addEventListener('touchstart', (e) => {
        const p = e.touches[0];
        touch = on && e.touches.length === 1 && Date.now() - scrolled > 150 && e.target.closest && !e.target.closest('input, textarea, [contenteditable]')
          && e.target.closest('#pane-side [role=listitem], #pane-side [role=row], [data-cs-drawer] :is([role=listitem], [role=row]), [data-cs-pane]:not(#main) :is(button, [role=button]):not(#main *)')
          ? { x: p.clientX, y: p.clientY, t: Date.now() } : null;
      }, { capture: true, passive: true });
      document.addEventListener('touchend', (e) => {
        const t = touch, p = e.changedTouches[0];
        touch = null;
        if (!t || Date.now() - t.t > 500 || Math.hypot(p.clientX - t.x, p.clientY - t.y) > 10) return;   // a scroll or a long press
        e.preventDefault();
        const at = { bubbles: true, cancelable: true, view: window, clientX: p.clientX, clientY: p.clientY, button: 0, pointerId: 1, pointerType: 'touch', isPrimary: true };
        for (const type of ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click'])
          e.target.dispatchEvent(type.startsWith('pointer') ? new PointerEvent(type, at) : new MouseEvent(type, at));
      }, { capture: true });
      // Tapping the chat that is already open (if Escape didn't close it) shows it again.
      document.addEventListener('click', (e) => {
        if (on && view === 'list' && e.target.closest && e.target.closest('#pane-side [role=listitem], #pane-side [role=row], [data-cs-drawer] :is([role=listitem], [role=row])')) {
          clearTimeout(closing);   // tapped while the last chat slides away: its close is not sent, so it cannot shut this one
          // Not if Back was pressed in the meantime: that chat stays closed.
          const at = Date.now();
          setTimeout(() => { if (closedAt < at && document.getElementById('main')) setView('chat'); }, 400);
        }
      }, true);
      // The offer goes before the page is drawn: hidden 60 ms later it had already pushed the screen up (John, 2026-12-09).
      // Text changed in place counts too, as WhatsApp reuses a toast's box for other news.
      // Text-only changes (typing) skip the rest, which measures the page.
      new MutationObserver((rs) => { if (!on || document.hidden) return; hideOffers(); if (!queued && rs.some(r => r.type === 'childList')) { queued = true; setTimeout(tick, 60); } })
        .observe(document.body, { childList: true, subtree: true, characterData: true });
      // Accounts not on screen skip the work above and catch up when shown.
      document.addEventListener('visibilitychange', () => { if (!document.hidden) tick(); });
      // A width change (computer width for the search, phone width after) is searched again without waiting for a page change.
      // Also while the account is off screen, so it is already one column when first shown.
      addEventListener('resize', () => { if (on) setTimeout(mark, 60); });
      new MutationObserver(fit).observe(document.head, { childList: true, subtree: true, attributes: true, attributeFilter: ['content'] });
      send({ type: 'view', chat: false });
      tellWide(false);   // a page reloaded after falling back starts floating again, not stacked
      fit();
    })();
    """#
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
    /// How often WhatsApp's paperclip asked for the file picker, for the self-test.
    private(set) var openPanelAsks = 0
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        openPanelAsks += 1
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
