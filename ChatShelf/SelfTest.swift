import AppKit
import ServiceManagement
import WebKit

/// Built-in self-test: `ChatShelf.app/Contents/MacOS/ChatShelf --selftest`.
/// Uses a throwaway shelf file, fake local pages and throwaway data stores, all deleted at the end.
/// Never opens WhatsApp, never asks for notification permission, never touches the Keychain.
@MainActor
enum SelfTest {
    struct Report {
        var lines: [String] = []
        var failures = 0
        var checks = 0
        var passed: Bool { failures == 0 && checks > 0 }
        var text: String { (lines + ["SELFTEST \(checks - failures)/\(checks) passed"]).joined(separator: "\n") }

        mutating func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
            checks += 1
            if ok { lines.append("PASS \(name)") } else { failures += 1; lines.append("FAIL \(name) \(detail())") }
        }
    }

    static let samples: [(String, AccountKind, Int)] = [
        ("Home", .personal, 3), ("Surf Shop", .business, 6), ("Family", .personal, 2), ("Rentals", .business, 0),
    ]

    /// A test model with the four made-up accounts from the mockup, pages loaded.
    static func sampleModel(updatesDock: Bool = true) async throws -> ShelfModel {
        let model = ShelfModel(mode: .test, file: RunMode.testFile(), notifier: Notifier(live: false))
        model.updatesDock = updatesDock
        try await addSamples(to: model)
        return model
    }

    @discardableResult
    static func addSamples(to model: ShelfModel) async throws -> [UUID] {
        var ids: [UUID] = []
        for (name, kind, unread) in samples {
            let account = try model.addAccount(name: name, kind: kind)
            model.fakeUnread[account.id] = unread
            ids.append(account.id)
        }
        // Fresh pages, so each fake page starts with its own count.
        await reopen(model)
        return ids
    }

    static func run() async -> Report {
        var report = Report()
        let model = ShelfModel(mode: .test, file: RunMode.testFile(), notifier: Notifier(live: false))
        report.check("starts empty", model.accounts.isEmpty && model.selected == nil)

        // Accounts and their data stores
        let ids = (try? await addSamples(to: model)) ?? []
        guard ids.count == 4 else {
            report.check("four accounts added", false, "\(ids.count)")
            await model.cleanUpTestRun()
            return report
        }
        report.check("four accounts added", model.accounts.count == 4, "\(model.accounts.count)")
        do {
            let stores = model.accounts.compactMap { model.pages[$0.id]?.webView.configuration.websiteDataStore }
            let storeIDs = stores.compactMap(\.identifier)
            report.check("each account has its own data store", Set(storeIDs).count == 4 && storeIDs == model.accounts.map(\.dataStoreID),
                         "\(storeIDs.count) stores")
            report.check("no store is the shared default", !stores.contains { $0 === WKWebsiteDataStore.default() } && stores.allSatisfy(\.isPersistent))
        }
        // Optional so they can be let go before the stores are deleted at the end.
        var homeStore = model.pages[ids[0]]?.webView.configuration.websiteDataStore
        var shopStore = model.pages[ids[1]]?.webView.configuration.websiteDataStore
        guard homeStore != nil, shopStore != nil else {
            report.check("pages made", false)
            await model.cleanUpTestRun()
            return report
        }

        // Cookies set in one account are not seen in another
        if let cookie = HTTPCookie(properties: [.domain: "chatshelf-selftest.invalid", .path: "/", .name: "who",
                                                                    .value: "home", .secure: "TRUE", .expires: Date().addingTimeInterval(600)]) {
            await homeStore?.httpCookieStore.setCookie(cookie)
            let home = await homeStore?.httpCookieStore.allCookies() ?? []
            let shop = await shopStore?.httpCookieStore.allCookies() ?? []
            shopStore = nil
            report.check("login cookies stay in their own account", home.contains { $0.name == "who" } && !shop.contains { $0.name == "who" },
                         "home \(home.count) shop \(shop.count)")
        } else {
            report.check("login cookies stay in their own account", false, "no cookie")
        }

        // Unread counts from the page title
        let expected = Dictionary(uniqueKeysWithValues: zip(ids, samples.map(\.2)))
        let counted = await waitUntil { ids.allSatisfy { model.unreadCount($0) == expected[$0] } }
        report.check("unread counts read from fake titles", counted, "\(ids.map { model.unreadCount($0) })")
        report.check("Dock badge shows the total", NSApp.dockTile.badgeLabel == "11", NSApp.dockTile.badgeLabel ?? "none")
        let family = ids[2]
        _ = try? await model.pages[family]?.webView.evaluateJavaScript("chatShelfTest.setUnread(5)")
        let changed = await waitUntil { model.unreadCount(family) == 5 }
        report.check("unread count follows a title change", changed && model.totalUnread == 14, "\(model.unreadCount(family))")
        report.check("desktop Safari user agent", model.pages[ids[0]]?.webView.customUserAgent == WebAddress.userAgent)
        await checkAdmin(model, &report)

        // Notifications through the bridge, and the Quiet switch
        let permission = try? await model.pages[ids[0]]?.webView.evaluateJavaScript("chatShelfTest.permission()") as? String
        report.check("page sees notifications as allowed", permission == "granted", permission ?? "nil")
        model.setQuiet(false)
        _ = try? await model.pages[ids[1]]?.webView.evaluateJavaScript("chatShelfTest.notify('Ana', 'Is the board ready?')")
        let posted = await waitUntil { model.notifier.posted.count == 1 }
        let first = model.notifier.posted.first
        report.check("web notification reaches the Mac", posted && first?.accountID == ids[1] && first?.notice.title == "Ana"
                     && first?.notice.body == "Is the board ready?", "\(model.notifier.posted.count)")
        model.setQuiet(true)
        _ = try? await model.pages[ids[1]]?.webView.evaluateJavaScript("chatShelfTest.notify('Ana', 'Hello?')")
        let held = await waitUntil { model.heldBack == 1 }
        report.check("Quiet holds notifications back", held && model.notifier.posted.count == 1, "held \(model.heldBack)")
        model.setQuiet(false)
        model.setNotifications(false)
        _ = try? await model.pages[ids[0]]?.webView.evaluateJavaScript("chatShelfTest.notify('Leo', 'Hi')")
        _ = await waitUntil { model.heldBack == 2 }
        report.check("Notifications off holds them back", model.heldBack == 2 && model.notifier.posted.count == 1)
        model.setNotifications(true)
        model.setSound(false)
        _ = try? await model.pages[ids[0]]?.webView.evaluateJavaScript("chatShelfTest.notify('Leo', 'Hi')")
        _ = await waitUntil { model.notifier.posted.count == 2 }
        report.check("sound off still notifies, silently", model.notifier.posted.count == 2 && model.notifier.posted.last?.sound == false)
        model.setSound(true)

        // Rename and relabel keep the login
        try? model.rename(ids[2], to: "Familia")
        model.setKind(ids[2], to: .business)
        let renamed = model.state.book.account(ids[2])
        report.check("rename and relabel keep the same store", renamed?.name == "Familia" && renamed?.kind == .business
                     && model.pages[ids[2]]?.webView.configuration.websiteDataStore.identifier == renamed?.dataStoreID)

        // Mute one account: no notification, but its count still counts
        model.setMuted(ids[1], true)
        let postedBefore = model.notifier.posted.count, heldBefore = model.heldBack
        _ = try? await model.pages[ids[1]]?.webView.evaluateJavaScript("chatShelfTest.notify('Ana', 'Muted?')")
        _ = await waitUntil { model.heldBack > heldBefore }
        report.check("a muted account gets no notifications but keeps its count", model.heldBack == heldBefore + 1
                     && model.notifier.posted.count == postedBefore && model.unreadCount(ids[1]) == 6 && model.totalUnread == 14)

        // Signed out: one notification even during Quiet, cleared by itself once signed back in
        await checkSignedOut(model, ids[0], &report)

        // Colors and order
        model.setColor(ids[0], .blue)
        model.move(ids[3], to: ids[1])
        model.move(ids[0], by: -1)
        report.check("color and drag order are kept; Move Up stops at the top", model.state.book.account(ids[0])?.color == .blue
                     && model.accounts.map(\.id) == [ids[0], ids[3], ids[1], ids[2]], "\(model.accounts.map(\.name))")
        model.move(ids[3], by: 1)
        report.check("Move Down swaps with the next account", model.accounts.map(\.id) == [ids[0], ids[1], ids[3], ids[2]])

        // Saved list
        model.select(ids[1])
        model.setQuiet(true)
        let saved = ShelfFile(directory: model.file.directory).load()
        report.check("account list, last account and Quiet are saved", saved == model.state && saved.book.selectedID == ids[1] && saved.quiet
                     && saved.book.account(ids[1])?.muted == true && saved.book.account(ids[0])?.color == .blue)
        model.setQuiet(false)
        model.setMuted(ids[1], false)
        model.setColor(ids[0], nil)
        model.move(ids[3], to: ids[2])

        await checkViewAndSettings(model, ids, &report)

        // Sleep and wake
        model.select(ids[0])
        let before = model.pages[ids[0]]?.loads ?? 0
        let otherBefore = model.pages[ids[1]]?.loads ?? 0
        model.didWake()
        let reloaded = await waitUntil { (model.pages[ids[0]]?.loads ?? 0) > before }
        report.check("visible account reloads after wake", reloaded && model.pages[ids[1]]?.loads == otherBefore)
        model.select(ids[1])
        let later = await waitUntil { (model.pages[ids[1]]?.loads ?? 0) > otherBefore }
        report.check("other accounts reload when shown after wake", later && model.staleAfterWake.count == 2)

        // In a window, hidden accounts stay in it and keep running, and know they are in the background
        do {
            let toolbar = PlainToolbarDelegate(model: model)
            let window = ShelfWindow.make(model: model, toolbarDelegate: toolbar)
            window.allowsOffscreen = true
            window.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
            window.orderFrontRegardless()
            model.select(ids[0])
            let webViews = ids.compactMap { model.pages[$0]?.webView }
            let placed = await waitUntil { webViews.allSatisfy { $0.window === window } && webViews.filter { !$0.isHidden } == [webViews[0]] }
            report.check("every account's page stays in the window", placed && webViews.filter { !$0.isHidden } == [webViews[0]],
                         "\(webViews.map { ($0.window != nil, $0.isHidden) })")
            let hidden = webViews[1]
            _ = try? await hidden.evaluateJavaScript("window.ticks = 0; setInterval(function () { window.ticks++ }, 100); 0")
            var ticks = 0
            for _ in 0..<10 where ticks == 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                ticks = (try? await hidden.evaluateJavaScript("window.ticks") as? Int) ?? 0
            }
            let state = try? await hidden.evaluateJavaScript("document.visibilityState") as? String
            report.check("a hidden account keeps running in the background", ticks > 0 && state == "hidden", "ticks \(ticks) \(state ?? "nil")")
            model.select(ids[1])
            _ = await waitUntil { !hidden.isHidden }
            report.check("switching shows that account without reloading it", !hidden.isHidden && webViews[0].isHidden
                         && model.pages[ids[1]]?.loads == otherBefore + 1, "loads \(model.pages[ids[1]]?.loads ?? 0)")
            // In the real window a click and a file dropped on the page reach the shown account's page, as AppKit finds them
            // (John 2026-12-12: files couldn't be dragged in or picked with +).
            window.contentView?.layoutSubtreeIfNeeded()
            let middle = hidden.convert(NSPoint(x: hidden.bounds.midX, y: hidden.bounds.midY), to: nil)
            let hit = window.contentView?.superview?.hitTest(middle) ?? window.contentView?.hitTest(middle)
            var target = hit
            while let view = target, view.registeredDraggedTypes.isEmpty { target = view.superview }
            let chain = sequence(first: hit, next: { $0?.superview }).prefix(8).map { $0.map { String(describing: type(of: $0)) } ?? "nil" }
            let others = webViews.filter { $0 !== hidden }
            report.check("only the shown account's page takes dropped files, never a hidden one",
                         others.allSatisfy { $0.registeredDraggedTypes.isEmpty } && !hidden.registeredDraggedTypes.isEmpty,
                         "hidden \(others.map { $0.registeredDraggedTypes.count }) shown \(hidden.registeredDraggedTypes.count)")
            model.showingDrafts = true
            let covered = await waitUntil { hidden.registeredDraggedTypes.isEmpty }
            model.showingDrafts = false
            let back = await waitUntil { !hidden.registeredDraggedTypes.isEmpty }
            report.check("a file dropped on the Drafts page doesn't reach the chat underneath", covered && back, "covered \(covered) back \(back)")
            model.showAdmin()
            let admin = model.admin.webView
            let adminShown = await waitUntil { !admin.isHidden && webViews.allSatisfy(\.isHidden) }
            model.select(ids[1])
            let adminHidden = await waitUntil { admin.isHidden && !hidden.isHidden }
            report.check("the Admin page stays in the window, shown in place of WhatsApp only while Admin is chosen",
                         adminShown && adminHidden && admin.window === window, "shown \(adminShown) hidden \(adminHidden)")
            report.check("in the real window a click and a dropped file reach the shown account's page",
                         hit?.isDescendant(of: hidden) == true && target === hidden,
                         "hit \(chain) drop target \(target.map { String(describing: type(of: $0)) } ?? "none") page types \(hidden.registeredDraggedTypes.count)")
            // The page's file button, clicked from a script (WebKit counts it as the person's click), asks Chat Shelf for the picker.
            // A click sent to the off-screen test window never reaches the page, so it can't test this (John 2026-12-12: + works).
            let scriptBefore = model.pages[ids[1]]?.openPanelAsks ?? 0
            _ = try? await hidden.evaluateJavaScript("document.getElementById('fake-attach').click(); 0")
            let scriptAsked = await waitUntil { (model.pages[ids[1]]?.openPanelAsks ?? 0) > scriptBefore }
            let scriptClicked = (try? await hidden.evaluateJavaScript("chatShelfTest.fileClicked") as? Bool) ?? false
            report.check("the page's file button, clicked, asks Chat Shelf for the file picker", scriptAsked, "page saw the click \(scriptClicked)")
            window.orderOut(nil)
            window.contentView = nil
            for webView in webViews { webView.removeFromSuperview(); webView.isHidden = false }
        }

        // A page that can't load says so and offers Try Again, which clears it once the page loads
        if let page = model.pages[ids[3]] {
            page.loadUnreachableForTest()
            let failed = await waitUntil { model.failedLoads.contains(ids[3]) }
            page.load()
            let back = await waitUntil { !model.failedLoads.contains(ids[3]) }
            report.check("a page that can't load is flagged, and Try Again clears it", failed && back && model.failedLoads.count == 0)
            // An address outside WhatsApp is turned away (sent to the browser); that must not look like a failed load
            let loadsBefore = page.loads
            page.webView.load(URLRequest(url: URL(string: "https://example.com/")!))
            _ = await waitUntil(seconds: 2) { model.failedLoads.contains(ids[3]) }
            report.check("a link sent to the browser is not a failed load", model.failedLoads.isEmpty && page.loads == loadsBefore)
        }

        // A message menu that would run off the bottom of the window is moved up into it, so Delete can be reached
        if let page = model.pages[ids[0]] {
            _ = try? await page.webView.evaluateJavaScript("document.body.insertAdjacentHTML('beforeend', '<div id=cs-menu role=application style=\\'position:fixed;left:0;height:200px;width:100px;top:' + (innerHeight - 50) + 'px\\'><ul><li>Delete</li></ul></div>'); document.body.click(); 0")
            // The page is out of its window by now, so WebKit slows its timers: wait rather than read once.
            var inside = false
            for _ in 0..<50 where !inside {
                inside = (try? await page.webView.evaluateJavaScript("(() => { const r = document.getElementById('cs-menu').getBoundingClientRect(); return r.bottom <= innerHeight - 7 && r.top > 0 })()")) as? Bool == true
                if !inside { try? await Task.sleep(nanoseconds: 100_000_000) }
            }
            _ = try? await page.webView.evaluateJavaScript("document.getElementById('cs-menu').remove(); 0")
            report.check("a message menu running off the bottom is moved into the window", inside)
        }

        // A download link saves the file (to a throwaway folder in test runs), and a second one never overwrites the first
        if let page = model.pages[ids[0]] {
            let click = "var a = document.createElement('a'); a.href = URL.createObjectURL(new Blob(['hello'], {type: 'text/plain'}));"
                + " a.download = 'shelf-test.txt'; document.body.appendChild(a); a.click(); 0"
            try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent("ChatShelf-downloads"))
            for _ in 0..<2 {
                let before = page.savedDownloads.count
                _ = try? await page.webView.evaluateJavaScript(click)
                _ = await waitUntil { page.savedDownloads.count > before
                    && (try? String(contentsOf: page.savedDownloads[before], encoding: .utf8)) == "hello" }
            }
            let names = page.savedDownloads.map(\.lastPathComponent)
            report.check("a download link saves the file without overwriting", names == ["shelf-test.txt", "shelf-test 2.txt"]
                         && page.savedDownloads.allSatisfy { (try? String(contentsOf: $0, encoding: .utf8)) == "hello" }, "\(names)")
            if let folder = page.savedDownloads.first?.deletingLastPathComponent() { try? FileManager.default.removeItem(at: folder) }
            let folder = URL(fileURLWithPath: "/tmp/shelf-check", isDirectory: true)
            report.check("a download name can't leave the folder or hide itself",
                         AccountPage.freeFile(named: "../../evil.txt", in: folder).path == "/tmp/shelf-check/evil.txt"
                         && AccountPage.freeFile(named: ".profile", in: folder).lastPathComponent == "Download.profile"
                         && AccountPage.freeFile(named: "", in: folder).lastPathComponent == "Download")
        }

        // Remove deletes only that account's store
        let rentals = model.state.book.account(ids[3])
        await model.remove(ids[3])
        let left = await storeIdentifiers()
        report.check("remove takes the account off", model.state.book.account(ids[3]) == nil && model.pages[ids[3]] == nil && model.accounts.count == 3)
        report.check("remove deletes its data store", rentals.map { !left.contains($0.dataStoreID) } == true && model.state.pendingStoreRemovals.isEmpty,
                     "pending \(model.state.pendingStoreRemovals.count)")
        let homeCookies = await homeStore?.httpCookieStore.allCookies() ?? []
        homeStore = nil
        report.check("other accounts keep their login", homeCookies.contains { $0.name == "who" } && left.contains(model.accounts[0].dataStoreID))
        report.check("Dock total drops removed account", NSApp.dockTile.badgeLabel == "\(model.totalUnread)")

        // Agent commands: read chats and type a reply without sending it, through the real socket
        await checkAgent(model, &report)
        await checkDraftsPage(model, &report)
        await checkNotificationReply(model, &report)
        checkActivityLog(model, &report)
        await checkFileDrop(model, &report)

        // Navigation stays on WhatsApp
        report.check("only WhatsApp Web stays in the window", WebAddress.staysInApp(WebAddress.whatsApp)
                     && !WebAddress.staysInApp(URL(string: "https://example.com/")!))

        let remaining = model.accounts.map(\.dataStoreID) + [model.admin.storeID]
        await model.cleanUpTestRun()
        let after = await storeIdentifiers()
        report.check("test stores and file cleaned up", remaining.allSatisfy { !after.contains($0) }
                     && !FileManager.default.fileExists(atPath: model.file.directory.path))
        return report
    }

    static func checkSignedOut(_ model: ShelfModel, _ id: UUID, _ report: inout Report) async {
        guard let webView = model.pages[id]?.webView else { return report.check("signed-out page", false) }
        model.setQuiet(true)
        let before = model.notifier.posted.count
        _ = try? await webView.evaluateJavaScript("chatShelfTest.signOut()")
        let out = await waitUntil { model.signedOut.contains(id) }
        let notice = model.notifier.posted.last
        report.check("a signed-out account is flagged with one notification, even during Quiet (silently)", out && model.notifier.posted.count == before + 1
                     && notice?.notice.title == "Home is signed out of WhatsApp" && notice?.accountID == id && notice?.sound == false,
                     "\(model.notifier.posted.count - before) sound \(notice?.sound ?? true)")
        var agentCode = ""
        do { _ = try await ChatReader.run("list", on: webView) } catch let error as AgentError { agentCode = error.code } catch {}
        report.check("the agent sees the same signed-out screen", agentCode == "signed_out", agentCode)
        // WhatsApp refreshing the code (a moment with neither screen) must not repeat the notification.
        _ = try? await webView.evaluateJavaScript("document.querySelector('[data-ref]').remove(); 0")
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        _ = try? await webView.evaluateJavaScript("chatShelfTest.signOut()")
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        report.check("no second notification for the same sign-out", model.signedOut.contains(id) && model.notifier.posted.count == before + 1)
        _ = try? await webView.evaluateJavaScript("chatShelfTest.signIn()")
        let back = await waitUntil { !model.signedOut.contains(id) }
        _ = try? await webView.evaluateJavaScript("chatShelfTest.signOut()")
        let again = await waitUntil { model.notifier.posted.count == before + 2 }
        report.check("signing back in clears the warning; a new sign-out notifies again", back && again,
                     "back \(back) posted \(model.notifier.posted.count - before)")
        _ = try? await webView.evaluateJavaScript("chatShelfTest.signIn()")
        _ = await waitUntil { !model.signedOut.contains(id) }
        model.setQuiet(false)
    }

    /// Next and Previous Unread Account, text size per account, Hide Chats, and the Settings window's switches.
    static func checkViewAndSettings(_ model: ShelfModel, _ ids: [UUID], _ report: inout Report) async {
        // Counts now: Home 3, Surf Shop 6, Familia 5, Rentals 0.
        model.select(ids[3])
        model.showNextUnread(1)
        let wrapped = model.state.book.selectedID
        model.showNextUnread(-1)
        let up = model.state.book.selectedID
        model.showNextUnread(1)
        report.check("Next and Previous Unread Account wrap around and skip accounts without unread",
                     wrapped == ids[0] && up == ids[2] && model.state.book.selectedID == ids[0]
                     && UnreadCount.nextUnread(after: ids[0], step: 1, counts: [:], in: model.state.book) == nil)

        // Text size: each account keeps its own, saved, and a new page starts at it.
        model.setZoom(ids[1], TextSize.bigger(1))
        model.forgetPage(ids[1])
        let shopZoom = model.state.book.account(ids[1]).map { model.page(for: $0).webView.pageZoom }
        let savedZoom = ShelfFile(directory: model.file.directory).load().book.account(ids[1])?.zoom
        report.check("each account keeps its own text size", shopZoom == 1.15 && savedZoom == 1.15
                     && model.pages[ids[0]]?.webView.pageZoom == 1 && TextSize.smaller(0.5) == 0.5 && TextSize.bigger(3) == 3,
                     "\(shopZoom ?? 0) \(savedZoom ?? 0)")
        model.setZoom(ids[1], 1)
        _ = await waitUntil { (model.pages[ids[1]]?.loads ?? 0) > 0 }

        // Hide Chats stays on when switching accounts, and the title says so.
        model.chatsHidden = true
        model.select(ids[1])
        report.check("Hide Chats stays on when switching accounts", model.chatsHidden
                     && model.selected.map(model.subtitle) == "Business · 6 unread · chats hidden", model.selected.map(model.subtitle) ?? "")
        model.chatsHidden = false

        // Settings stay in the throwaway file; Open at login never reaches the Mac's login items.
        let loginBefore = SMAppService.mainApp.status
        model.setOpensAtLogin(true)
        model.setMenuBarIcon(true)
        model.setShortcut(KeyShortcut(keyCode: 13, modifiers: KeyShortcut.control | KeyShortcut.option, key: "w"))
        model.setAgentAccess(false)
        let saved = ShelfFile(directory: model.file.directory).load()
        report.check("settings are saved only in the test run's own file, and never add a login item",
                     model.file.directory != ShelfFile.standard().directory && model.opensAtLogin
                     && SMAppService.mainApp.status == loginBefore && saved.menuBarIcon && !saved.agentAccess
                     && saved.shortcut?.display == "⌃⌥W" && saved.shortcut?.carbonModifiers == 0x1800, "\(saved.shortcut?.display ?? "none")")
        model.setOpensAtLogin(false)
        model.setMenuBarIcon(false)
        model.setShortcut(nil)
        model.setAgentAccess(true)

        // The shortcut from anywhere needs ⌘ or ⌃ and can't be a Mac standard or one of Chat Shelf's own menu shortcuts.
        let appMenu = NSMenu(), sub = NSMenu()
        appMenu.addItem(withTitle: "Chat Shelf", action: nil, keyEquivalent: "").submenu = sub
        sub.addItem(NSMenuItem(title: "Quiet", action: nil, keyEquivalent: "D"))
        func problem(_ modifiers: UInt, _ key: String) -> String? {
            ShortcutRecorder.problem(with: KeyShortcut(keyCode: 0, modifiers: modifiers, key: key), menu: appMenu)
        }
        let (cmd, opt, ctrl, shift) = (KeyShortcut.command, KeyShortcut.option, KeyShortcut.control, KeyShortcut.shift)
        report.check("the shortcut recorder refuses typing keys, Mac standards and Chat Shelf's own menu shortcuts",
                     problem(opt, "w") != nil && problem(shift | opt, "w") != nil && problem(0, "w") != nil
                     && problem(cmd, "c") != nil && problem(cmd, "⇥") != nil && problem(cmd, "Space") != nil
                     && problem(shift | cmd, "D")?.contains("Quiet") == true && problem(ctrl | opt, "w") == nil && problem(shift | cmd, "c") == nil,
                     "\(problem(shift | cmd, "D") ?? "nil")")

        let menu = MenuBarIcon.items(model)
        report.check("the menu bar menu lists accounts with counts, then Quiet and Open Chat Shelf",
                     menu.map(\.title) == model.accounts.map(\.name) + ["", "Quiet", "Open Chat Shelf"]
                     && menu.prefix(model.accounts.count).map { $0.badge?.itemCount ?? 0 } == model.accounts.map { model.unreadCount($0.id) },
                     "\(menu.map(\.title))")
    }

    /// Runs the agent commands against a fake page, over a throwaway socket like the CLI uses.
    static func checkAgent(_ model: ShelfModel, _ report: inout Report) async {
        let path = NSHomeDirectory() + "/agent-selftest.sock"
        let server = AgentSocket.listen(at: path) { request in await AgentRouter.handle(request, model: model) }
        defer { close(server); unlink(path) }
        func ask(_ command: String, _ args: [String: String] = [:]) async -> JSONObject {
            let request = JSON.data(["command": command, "args": args, "agent": "claude-code"])
            let reply = await Task.detached { try? AgentSocket.exchange(request, path: path) }.value ?? Data()
            return (try? JSONSerialization.jsonObject(with: reply) as? JSONObject) ?? [:]
        }
        let status = await ask("status")
        let listed = ((status["result"] as? JSONObject)?["accounts"] as? [JSONObject])?.compactMap { $0["name"] as? String } ?? []
        report.check("agent status lists the accounts over the socket", server >= 0 && listed == model.accounts.map(\.name), "\(status)")

        let account = model.accounts[0].name
        let chats = ((await ask("chats list", ["account": account])["result"] as? JSONObject)?["chats"] as? [JSONObject]) ?? []
        report.check("agent lists chats with unread, last message and whose it is", chats.count == 2 && chats.first?["name"] as? String == "Ana"
                     && chats.first?["unread"] as? Int == 2 && chats.first?["preview"] as? String == "Great, I can pick it up at 4"
                     && chats.allSatisfy { $0["lastFromMe"] as? Bool == false && $0["isGroup"] as? Bool == false && $0["number"] is NSNull }
                     && chats.map { $0["lastTime"] as? String } == ["4:04 PM", "4:00 PM"], "\(chats)")

        let read = (await ask("chats read", ["account": account, "chat": "ana"])["result"] as? JSONObject) ?? [:]
        let messages = read["messages"] as? [JSONObject] ?? []
        report.check("agent reads a chat's messages as on the live page: John's own by the sent tick, no number from the name, dates skipped, a reply's own text not its quote",
                     read["chat"] as? String == "Ana" && read["number"] is NSNull && read["jid"] is NSNull && messages.count == 5
                     && messages.first?["sender"] as? String == "Ana" && messages.map { $0["fromMe"] as? Bool } == [false, true, false, false, false]
                     && messages.last?["text"] as? String == "Great, I can pick it up at 4", "\(read)")
        report.check("a photo and a voice note show as placeholders with their time",
                     messages.count == 5 && messages[2]["text"] as? String == "[photo]" && messages[2]["media"] as? String == "photo"
                     && messages[3]["text"] as? String == "[voice note 0:19]" && messages[3]["time"] as? String == "4:03 PM", "\(messages)")
        report.check("agents never get a Playa Pages sign-in link", messages.count == 5
                     && messages[1]["text"] as? String == "Almost. Sign in here: [sign-in link hidden]" && !JSON.string(read).contains("0123456789abcdef"),
                     "\(messages)")
        let inspected = (await ask("chats inspect", ["account": account])["result"] as? JSONObject) ?? [:]
        report.check("chats inspect shows the page's structure with digits masked and no message text",
                     (inspected["messageRows"] as? [JSONObject])?.count == 4 && (inspected["listRows"] as? [JSONObject])?.count == 2
                     && JSON.string(inspected).contains("wds-ic-read") && !JSON.string(inspected).contains("pick it up"), "\(inspected)")
        if #available(macOS 15, *), let page = model.pages[model.accounts[0].id] {
            // A Spanish message from the other person, and one of the account's own (with its sent tick).
            _ = try? await page.webView.evaluateJavaScript("document.querySelector('#main .log').insertAdjacentHTML('beforeend', `<div role=row id=cs-es><div data-id=3EB0ES1><div class=copyable-text data-pre-plain-text=\"[4:30 PM] Ana: \"><span class=selectable-text>¿Puedes traer la tabla mañana por la mañana, por favor?</span></div></div></div><div role=row id=cs-es-mine><div data-id=3EB0ES2><div class=copyable-text data-pre-plain-text=\"[4:31 PM] Me: \"><span class=selectable-text>Sí, claro, la llevo mañana temprano a la tienda.</span></div><span aria-label=\" Read \"><svg><title>wds-ic-read</title></svg></span></div></div>`); chatShelfLanguages({}); 0")
            var shown = false
            for _ in 0..<50 where !shown {
                shown = (try? await page.webView.evaluateJavaScript("!!document.querySelector('#cs-es .cs-tr-btn')")) as? Bool == true
                if !shown { try? await Task.sleep(nanoseconds: 100_000_000) }
            }
            let hidden = (try? await page.webView.evaluateJavaScript("document.hidden")) as? Bool
            report.check("a message in another language gets a Translate button", shown, "page hidden \(String(describing: hidden))")
            report.check("the account's own messages and English ones get no Translate button",
                         (try? await page.webView.evaluateJavaScript("!document.querySelector('#cs-es-mine .cs-tr-btn') && !document.querySelector('#main .log [role=row]:not([id^=cs-es]) .cs-tr-btn:not(.cs-vn)')")) as? Bool == true)
            _ = try? await page.webView.evaluateJavaScript("document.getElementById('cs-es').remove(); document.getElementById('cs-es-mine').remove(); 0")
            func becomes(_ script: String) async -> Bool {
                for _ in 0..<50 {
                    if (try? await page.webView.evaluateJavaScript(script)) as? Bool == true { return true }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                return false
            }
            // The page is hidden, so it is told to look again rather than waiting for it to notice the change.
            _ = try? await page.webView.evaluateJavaScript(FakePage.voiceNotes + "; chatShelfLanguages({}); 0")
            report.check("a voice note from the other person gets Transcribe and translate, the account's own none",
                         await becomes("!!document.querySelector('#cs-vn .cs-vn') && !document.querySelector('#cs-vn-mine .cs-vn')"))
            _ = try? await page.webView.evaluateJavaScript("document.querySelector('#cs-vn .cs-vn').click(); 0")
            let heard = await becomes("document.querySelector('#cs-vn .cs-vn-box').hasAttribute('data-cs-heard') && csVnAudio.paused && !csVnAudio.muted")
            let state = (try? await page.webView.evaluateJavaScript("JSON.stringify({ heard: document.querySelector('#cs-vn .cs-vn-box').hasAttribute('data-cs-heard'), paused: csVnAudio.paused, muted: csVnAudio.muted, box: document.querySelector('#cs-vn .cs-vn-box').textContent })")) as? String ?? ""
            report.check("Transcribe and translate catches the voice note's sound, then leaves the player stopped and unmuted", heard, state)
            _ = try? await page.webView.evaluateJavaScript("document.getElementById('cs-vn').remove(); document.getElementById('cs-vn-mine').remove(); 0")
        }
        // Phone numbers in short groups and in other scripts' digits, which no digit run of five gives away.
        let grouped = "document.getElementById('main').insertAdjacentHTML('beforeend', '<span class=cs-grouped>ring 8888-1111, +506 8888 1111 or \u{0668}\u{0668}\u{0668}\u{0668}\u{0661}\u{0661}\u{0661}\u{0661}</span>')"
        _ = try? await model.pages[model.accounts[0].id]?.webView.evaluateJavaScript(grouped)
        let snapped = await ask("chats snapshot", ["account": account])
        let snapshot = snapped["result"] as? JSONObject ?? [:]
        _ = try? await model.pages[model.accounts[0].id]?.webView.evaluateJavaScript("document.querySelector('.cs-grouped').remove()")
        let copy = snapshot["html"] as? String ?? ""
        report.check("chats snapshot copies the page with every name, message, number and link made up",
                     copy.contains("id=\"pane-side\"") && copy.contains("<style>") && !copy.contains("<script") && snapshot["chatOpen"] as? Bool == true
                     && ["Leo Surf", "board ready", "pick it up", "Thanks for the wax", "50688881111", "playapages", "0123456789abcdef",
                         "8888-1111", "8888 1111", "\u{0668}\u{0668}"].allSatisfy { !copy.contains($0) }
                     && (snapshot["checked"] as? Int ?? 0) >= 4, "\(snapped["error"] ?? "") \(snapshot["archived"] ?? "") \(snapshot["checked"] ?? "") \(copy.prefix(300))")
        _ = try? await model.pages[model.accounts[0].id]?.webView.evaluateJavaScript("chatShelfTest.mislabel()")
        let mislabelled = await ask("chats read", ["account": account, "chat": "Ana"])
        report.check("when nothing marks John's messages but they sit on his side, reading fails loudly instead of passing them off as theirs",
                     (mislabelled["error"] as? JSONObject)?["code"] as? String == "invalid"
                     && ((mislabelled["error"] as? JSONObject)?["message"] as? String ?? "").contains("can't tell John's own messages"), "\(mislabelled)")

        model.setQuiet(false)
        let postedBefore = model.notifier.posted.count
        let firstWebView = model.pages[model.accounts[0].id]?.webView
        let draft = await ask("reply draft", ["account": account, "chat": "Leo Surf", "text": "¡Nos vemos a las 4!\n\nGracias",
                                              "english": "See you at 4!\n\nThanks", "note": "Check the board first.", "note-link": "https://playapages.com/admin"])
        let typed = try? await firstWebView?.evaluateJavaScript("chatShelfTest.draft()") as? String
        let sentByPage = try? await firstWebView?.evaluateJavaScript("chatShelfTest.sent.length") as? Int
        let drafted = draft["result"] as? JSONObject
        let queued = model.drafts.first
        // The test page sends on Enter, as WhatsApp does: anything typed as Enter would show up in `sent`.
        report.check("agent's reply goes to Drafts with its line breaks and English; nothing typed or sent", drafted?["drafted"] as? Bool == true
                     && drafted?["sent"] as? Bool == false && drafted?["waitingIn"] as? String == "Drafts" && typed == "" && sentByPage == 0
                     && model.drafts.count == 1 && queued?.chat == "Leo Surf" && queued?.text == "¡Nos vemos a las 4!\n\nGracias"
                     && queued?.english == "See you at 4!\n\nThanks" && queued?.agent == "Claude",
                     "\(draft) typed \(typed ?? "nil") sent \(sentByPage ?? -1) \(String(describing: queued))")
        report.check("a draft notes the message it answers (their newest by default), the note and its link, and is saved",
                     queued?.theirMessages == [TheirMessage(text: "Thanks for the wax", time: "4:00 PM")] && queued?.number == "+50688882222"
                     && queued?.note == "Check the board first."
                     && queued?.noteLink?.absoluteString == "https://playapages.com/admin" && queued?.stale == false
                     && queued?.preview == "Thanks for the wax" && model.file.loadDrafts() == model.drafts, "\(String(describing: queued))")
        let again = await ask("reply draft", ["account": account, "chat": "Leo Surf", "text": "Other", "their-text": "Gracias por la cera",
                                              "their-english": "Thanks for the wax"])
        report.check("a newer draft for the same chat replaces the older one; They wrote is always their real newest message",
                     (again["result"] as? JSONObject)?["replacedOlderDraft"] as? Bool == true && model.drafts.count == 1
                     && model.drafts.first?.text == "Other"
                     && model.drafts.first?.theirMessages == [TheirMessage(text: "Thanks for the wax", time: "4:00 PM", english: "Thanks for the wax")], "\(again)")
        var dropped: [Bool] = []
        for link in ["javascript:alert(1)", "https://playapages.com.evil.example/admin", "http://playapages.com/admin", "https://example.com/"] {
            let reply = await ask("reply draft", ["account": account, "chat": "Leo Surf", "text": "Hi", "note-link": link])
            dropped.append((reply["result"] as? JSONObject)?["noteLinkShown"] as? Bool == false && model.drafts.first?.noteLink == nil)
        }
        report.check("a note link to anywhere but https://playapages.com is dropped", dropped == [true, true, true, true], "\(dropped)")
        let agentNotice = model.notifier.posted.last
        report.check("an agent's draft gives one notification naming the agent, chat and account, and opens Drafts",
                     model.notifier.posted.count == postedBefore + 6 && agentNotice?.notice.title == "Claude drafted a reply to Leo Surf"
                     && agentNotice?.notice.body == "\(account) · waiting in Drafts" && agentNotice?.notice.tag.hasPrefix(Notifier.draftTag) == true
                     && agentNotice?.kind == .plain, "\(model.notifier.posted.count - postedBefore) \(agentNotice?.notice.title ?? "")")
        let activity = model.activity.prefix(8).map { "\($0.agent)|\($0.what)|\($0.account)" }
        report.check("Agent Activity lists what the agent did, newest first", activity == Array(repeating: "Claude|Drafted a reply to Leo Surf · waiting in Drafts|\(account)", count: 6) + [
            "Claude|Saved a made-up copy of WhatsApp's page|\(account)", "Claude|Read the chat with Ana|\(account)",
        ] && model.file.loadActivity() == model.activity, "\(activity)")
        // During Quiet the agent's notification is held back like any other.
        model.setQuiet(true)
        let heldBefore = model.heldBack, postedQuiet = model.notifier.posted.count
        let quietDraft = await ask("reply draft", ["account": account, "chat": "Leo Surf", "text": "Later"])
        report.check("an agent's draft notification waits during Quiet", (quietDraft["result"] as? JSONObject)?["drafted"] as? Bool == true
                     && model.heldBack == heldBefore + 1 && model.notifier.posted.count == postedQuiet, "\(quietDraft)")
        model.setQuiet(false)
        let discarded = await ask("drafts discard", ["account": account, "chat": "Leo Surf"])
        let noDraft = await ask("drafts discard", ["account": account, "chat": "Leo Surf"])
        report.check("an agent can discard a draft, and is told when there is none", (discarded["result"] as? JSONObject)?["discarded"] as? String == "Leo Surf"
                     && model.drafts.isEmpty && (noDraft["error"] as? JSONObject)?["code"] as? String == "not_found", "\(discarded) \(noDraft)")

        // Never switching chats under John: text in the open chat's box stops a read of another chat.
        let leoPage = model.pages[model.accounts[0].id]?.webView
        _ = try? await leoPage?.evaluateJavaScript("document.querySelector('#main footer [contenteditable]').textContent = 'John typing'; true")
        let underJohn = await ask("chats read", ["account": account, "chat": "Ana"])
        let stayed = try? await leoPage?.evaluateJavaScript("document.querySelector('#main header span').getAttribute('title')") as? String
        _ = try? await leoPage?.evaluateJavaScript("document.querySelector('#main footer [contenteditable]').textContent = ''; true")
        report.check("an agent never switches chats while John has text in a WhatsApp box", (underJohn["error"] as? JSONObject)?["code"] as? String == "busy"
                     && stayed == "Leo Surf", "\(underJohn) \(stayed ?? "nil")")

        let partial = await ask("reply draft", ["account": account, "chat": "Leo", "text": "Hi"])
        report.check("agent never picks a chat by part of its name", (partial["error"] as? JSONObject)?["code"] as? String == "not_found", "\(partial)")

        let missing = await ask("chats read", ["account": account, "chat": "Nobody"])
        let noAccount = await ask("chats list")
        report.check("agent errors say what to do", (missing["error"] as? JSONObject)?["code"] as? String == "not_found"
                     && (noAccount["error"] as? JSONObject)?["code"] as? String == "usage", "\(missing) \(noAccount)")
        let quietBefore = model.state.quiet, soundBefore = model.state.soundOn
        let set = (await ask("settings set", ["quiet": quietBefore ? "off" : "on", "sound": "1"])["result"] as? JSONObject) ?? [:]
        let shown = (await ask("settings show")["result"] as? JSONObject) ?? [:]
        report.check("agent changes and reads settings", set["quiet"] as? Bool == !quietBefore && shown["quiet"] as? Bool == !quietBefore
                     && shown["sound"] as? Bool == true && model.state.quiet == !quietBefore, "\(set) \(shown)")
        let badFlag = await ask("settings set", ["quiet": "maybe"])
        report.check("agent rejects a bad on/off value", (badFlag["error"] as? JSONObject)?["code"] as? String == "usage", "\(badFlag)")
        model.setQuiet(quietBefore)
        model.setSound(soundBefore)
        model.setAgentAccess(false)
        let refused = [await ask("status"), await ask("reply draft", ["account": account, "chat": "Leo Surf", "text": "Hi"])]
        report.check("with agent access off, every agent request is refused with the plain message",
                     refused.allSatisfy { ($0["error"] as? JSONObject)?["message"] as? String == "Agent access is turned off in Chat Shelf." }, "\(refused)")
        model.setAgentAccess(true)
        report.check("there is no command that sends",!AgentCommands.all.contains { $0.name.contains("send") })

        // Waiting for a new message: answers when one comes in, even during Quiet, without holding up other agents.
        model.setQuiet(true)
        async let waited = ask("wait", ["timeout": "10"])
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        let started = Date()
        let meanwhile = await ask("status")
        let notBlocked = meanwhile["ok"] as? Bool == true && Date().timeIntervalSince(started) < 2
        _ = try? await model.pages[model.accounts[1].id]?.webView.evaluateJavaScript("chatShelfTest.notify('Ana', 'Still there?')")
        let arrived = (await waited)["result"] as? JSONObject ?? [:]
        report.check("wait answers with the account and chat of a new message, even during Quiet, and doesn't block others",
                     arrived["arrived"] as? Bool == true && arrived["account"] as? String == model.accounts[1].name
                     && arrived["chat"] as? String == "Ana" && notBlocked, "\(arrived) notBlocked \(notBlocked)")
        model.setQuiet(false)
        let timer = Date()
        async let onlyFirst = ask("wait", ["timeout": "2", "account": account])
        try? await Task.sleep(nanoseconds: 500_000_000)
        _ = try? await model.pages[model.accounts[1].id]?.webView.evaluateJavaScript("chatShelfTest.notify('Ana', 'Other account')")
        let timedOut = await onlyFirst
        let elapsed = Date().timeIntervalSince(timer)
        report.check("wait for one account ignores others and ends cleanly at its timeout",
                     timedOut["ok"] as? Bool == true && (timedOut["result"] as? JSONObject)?["arrived"] as? Bool == false
                     && elapsed >= 2 && elapsed < 5, "\(timedOut) \(elapsed)")
        let cutAt = Date()
        async let cut = ask("wait", ["timeout": "20"])
        try? await Task.sleep(nanoseconds: 500_000_000)
        model.setAgentAccess(false)
        let cutReply = await cut
        let cutAfter = Date().timeIntervalSince(cutAt)
        model.setAgentAccess(true)
        report.check("turning agent access off ends a waiting agent's wait with the plain message",
                     (cutReply["error"] as? JSONObject)?["message"] as? String == "Agent access is turned off in Chat Shelf." && cutAfter < 3,
                     "\(cutReply) \(cutAfter)")

        // A number with no chat yet: the page goes to WhatsApp's send?phone= address and the reply is typed into the new chat.
        let firstPage = model.pages[model.accounts[0].id]
        let fresh = await ask("reply draft", ["account": account, "chat": "+506 8734 9268", "text": "Hola\nHi"])
        let freshBox = try? await firstPage?.webView.evaluateJavaScript("chatShelfTest.draft()") as? String
        let freshSent = try? await firstPage?.webView.evaluateJavaScript("chatShelfTest.sent.length") as? Int
        report.check("agent starts a new chat by phone number and its draft waits in Drafts, nothing typed or sent",
                     (fresh["result"] as? JSONObject)?["drafted"] as? Bool == true && (fresh["result"] as? JSONObject)?["sent"] as? Bool == false
                     && freshBox == "" && freshSent == 0 && model.drafts.first?.chat == "+50687349268" && model.drafts.first?.theirMessages == []
                     && model.drafts.first?.number == "+50687349268",
                     "\(fresh) box \(freshBox ?? "nil") sent \(freshSent ?? -1)")
        let reread = (await ask("chats read", ["account": account, "chat": "+50687349268"])["result"] as? JSONObject) ?? [:]
        report.check("agent reads a chat by its number, with an empty message box",
                     reread["draft"] as? String == "" && (reread["messages"] as? [JSONObject])?.isEmpty == true, "\(reread)")
        let invalid = await ask("reply draft", ["account": account, "chat": "+506 0000 0000", "text": "Hola"])
        let invalidError = invalid["error"] as? JSONObject
        report.check("a number that is not on WhatsApp gets a clear error and nothing typed",
                     invalidError?["code"] as? String == "not_found"
                     && (invalidError?["message"] as? String ?? "").contains("Phone number shared via url is invalid."), "\(invalid)")
        let local = await ask("reply draft", ["account": account, "chat": "8734 9268", "text": "Hola"])
        report.check("a number without its + country code is never guessed", (local["error"] as? JSONObject)?["code"] as? String == "not_found",
                     "\(local)")
        // English: a reply, or their messages since John's last reply, clearly in another language need the helper's English.
        let spanish = await ask("reply draft", ["account": account, "chat": "Leo Surf", "text": "¿Cuándo puede pasar a recoger la tabla mañana?"])
        _ = try? await firstPage?.webView.evaluateJavaScript("chatShelfTest.incoming('Leo Surf', '¿Me puede guardar una tabla para el sábado?')")
        let theirSpanish = await ask("reply draft", ["account": account, "chat": "Leo Surf", "text": "Sure, it's yours."])
        report.check("reply draft refuses a reply or their messages not in English without the English",
                     (spanish["error"] as? JSONObject)?["code"] as? String == "usage" && (theirSpanish["error"] as? JSONObject)?["code"] as? String == "usage"
                     && ((theirSpanish["error"] as? JSONObject)?["message"] as? String ?? "").contains("¿Me puede guardar"), "\(spanish) \(theirSpanish)")
        let rich = await ask("reply draft", ["account": account, "chat": "Leo Surf", "text": "Sure, it's yours.",
                                             "their-english": JSON.string(["", "Can you keep a board for me for Saturday?"]),
                                             "business": "Leo Surf School", "listing": "leo-surf", "did": "Nothing yet", "unsure": "Which board?"])
        let kept = model.drafts.first
        report.check("their messages since John's last reply are kept, each with its English, with the helper's business, listing, did and unsure",
                     (rich["result"] as? JSONObject)?["theirMessages"] as? Int == 2 && kept?.theirMessages.map(\.text) == ["Thanks for the wax", "¿Me puede guardar una tabla para el sábado?"]
                     && kept?.theirMessages.map(\.english) == [nil, "Can you keep a board for me for Saturday?"] && kept?.business == "Leo Surf School"
                     && kept?.listing == "leo-surf" && kept?.did == "Nothing yet" && kept?.unsure == "Which board?", "\(rich) \(String(describing: kept))")
        let repeated = try? AgentCLI.parse(["--chat", "Leo Surf", "--text", "Hi", "--their-english", "One", "--their-english", "Two"],
                                          for: AgentCommands.all.first { $0.name == "reply draft" }!)
        report.check("--their-english given twice reaches Chat Shelf as a list", DraftQueue.englishList(repeated?["their-english"]) == ["One", "Two"],
                     "\(String(describing: repeated))")
        let loadsBefore = firstPage?.loads ?? 0
        firstPage?.load()
        _ = await waitUntil { (firstPage?.loads ?? 0) > loadsBefore }
    }

    /// The Drafts page: Send (only when nothing newer came in, or Send Anyway), Edit, Discard, the newer-message
    /// warning, and drafts kept across a restart. Sends only into the fake page.
    static func checkDraftsPage(_ model: ShelfModel, _ report: inout Report) async {
        model.setDrafts([])
        let account = model.accounts[0]
        guard let webView = model.pages[account.id]?.webView else { return report.check("drafts page", false) }
        func draft(_ chat: String, _ text: String) async -> Draft? {
            _ = try? await model.draftReply(Args(values: ["account": account.name, "chat": chat, "text": text], agent: "Claude"), in: account)
            return model.drafts.first { $0.chat == chat }
        }
        func js<T>(_ script: String) async -> T? { try? await webView.evaluateJavaScript(script) as? T }
        let ana = await draft("Ana", "See you at 4!"), leo = await draft("Leo Surf", "Glad you like it.")
        report.check("drafts are newest first and kept across a restart", model.drafts.map(\.chat) == ["Leo Surf", "Ana"]
                     && ShelfModel(mode: .test, file: model.file, notifier: Notifier(live: false)).drafts == model.drafts, "\(model.drafts.map(\.chat))")

        model.showDrafts()
        await model.sendDraft(leo?.id ?? UUID())
        let sent: [String] = await js("chatShelfTest.sent") ?? []
        report.check("Send types the reply in its chat, presses send and takes the draft off", sent == ["Glad you like it."]
                     && model.drafts.map(\.chat) == ["Ana"] && model.draftProblems.isEmpty, "\(sent) \(model.drafts.map(\.chat)) \(model.draftProblems)")

        let _: Bool? = await js("chatShelfTest.incoming('Ana', 'Actually, can I come at 5?')")
        await model.sendDraft(ana?.id ?? UUID())
        let afterStale: [String] = await js("chatShelfTest.sent") ?? []
        report.check("Send refuses when they wrote again after the draft, and shows the warning",
                     afterStale.count == 1 && model.drafts.first?.stale == true, "\(afterStale) \(String(describing: model.drafts.first))")
        let _: Bool? = await js("chatShelfTest.incoming('Ana', 'Or 6?')")
        await model.sendDraft(ana?.id ?? UUID())
        let again: [String] = await js("chatShelfTest.sent") ?? []
        report.check("Send Anyway still refuses when they wrote yet again after the warning", again.count == 1 && model.drafts.count == 1, "\(again)")
        await model.sendDraft(ana?.id ?? UUID())
        let anyway: [String] = await js("chatShelfTest.sent") ?? []
        report.check("Send Anyway, once the warning shows, sends it", anyway.last == "See you at 4!" && model.drafts.isEmpty, "\(anyway)")

        // The wrong-chat guard: Send refuses when the chat that opens has another number than the draft was made for.
        let numbered = await draft("Leo Surf", "Number check")
        let _: Bool? = await js("chatShelfTest.renumber('Leo Surf', '50699990000')")
        await model.sendDraft(numbered?.id ?? UUID())
        let notSent: [String] = await js("chatShelfTest.sent") ?? []
        report.check("Send refuses a chat whose number changed since the draft", notSent.count == anyway.count && model.drafts.count == 1
                     && (model.draftProblems[numbered?.id ?? UUID()] ?? "").contains("has +506 9999 0000, not +506 8888 2222"), "\(model.draftProblems)")
        // The name can't show the number any more: Send opens the chat by the draft's number instead (the page loads again).
        let _: Bool? = await js("chatShelfTest.renumber('Leo Surf', '')")
        await model.sendDraft(numbered?.id ?? UUID())
        let unreadable: [String] = await js("chatShelfTest.sent") ?? []
        report.check("Send goes by the draft's number when the chat's number can't be read by its name", unreadable == ["Number check"]
                     && model.drafts.isEmpty && model.draftProblems.isEmpty, "\(unreadable) \(model.draftProblems)")

        // John's own message in the chat is not "they wrote again"; theirs is, found from the chat list without opening it.
        let leo2 = await draft("Leo Surf", "One more thing")
        let _: Bool? = await js("document.querySelector('#main footer [contenteditable]').textContent = 'From John'; send(); true")
        await model.checkDrafts()
        let mineOK = model.drafts.first?.stale == false
        let _: Bool? = await js("chatShelfTest.incoming('Leo Surf', 'Ok!')")
        model.showDrafts()
        let marked = await waitUntil { model.drafts.first?.stale == true }
        report.check("the warning comes from their new message, not John's own", mineOK && marked, "mine \(mineOK) marked \(marked)")

        model.editingDraft = leo2?.id
        model.select(account.id) // what an agent's `account show` does
        let during = await draft("Leo Surf", "Agent during edit")
        report.check("an agent can't replace a draft John is editing, even after showing an account",
                     during?.id == leo2?.id && during?.text == "One more thing" && model.editingDraft == leo2?.id, "\(String(describing: during))")
        model.editingDraft = nil
        model.showDrafts()
        model.editDraft(leo2?.id ?? UUID(), text: "Edited\nreply")
        report.check("Edit changes the reply and saves it", model.drafts.first?.text == "Edited\nreply" && model.file.loadDrafts().first?.text == "Edited\nreply")
        let replaced = await draft("Leo Surf", "Agent again")
        report.check("an agent can't replace a draft John changed", replaced?.text == "Edited\nreply" && model.drafts.count == 1)
        var refused = false
        do { _ = try await AgentCommands.all.first { $0.name == "drafts discard" }?.run(Args(values: ["account": account.name, "chat": "Leo Surf"]), model) } catch { refused = true }
        report.check("an agent can't discard a draft John changed", refused && model.drafts.count == 1)
        await model.sendDraft(leo2?.id ?? UUID()) // refuses once: "Ok!" came after the draft
        let _: Bool? = await js("document.querySelector('#main footer [contenteditable]').textContent = 'John is typing'; true")
        let sentBefore = (await js("chatShelfTest.sent") as [String]?)?.count ?? -1
        await model.sendDraft(leo2?.id ?? UUID())
        let busy: [String] = await js("chatShelfTest.sent") ?? []
        report.check("Send never touches a message box that already has text", busy.count == sentBefore && model.drafts.count == 1
                     && (model.draftProblems[leo2?.id ?? UUID()] ?? "").contains("already has text"), "\(busy) \(model.draftProblems)")
        let _: Bool? = await js("document.querySelector('#main footer [contenteditable]').textContent = ''; true")
        model.discardDraft(leo2?.id ?? UUID())
        report.check("Discard takes the draft off for good", model.drafts.isEmpty && model.file.loadDrafts().isEmpty && model.draftProblems.isEmpty)
        // WhatsApp turns a "- " line into a "• " bullet as it is typed; the typed-in check must still know the reply.
        let list = await draft("Leo Surf", "Two things:\n- Bring towels\n- Come at 4")
        await model.sendDraft(list?.id ?? UUID())
        let listSent: [String] = await js("chatShelfTest.sent") ?? []
        report.check("Send accepts a reply whose \"- \" lines WhatsApp turns into bullets", listSent.last == "Two things:\n• Bring towels\n• Come at 4"
                     && model.drafts.isEmpty && model.draftProblems.isEmpty, "\(listSent) \(model.draftProblems)")

        // A first invite to a number WhatsApp shows by a business name: the draft keeps the number, and Send finds the chat by it,
        // since a chat with no messages yet is not in the chat list.
        _ = await draft("+506 6155 4517", "Hola Pet Shop")
        let invite = model.drafts.first { $0.chat == "Pet Shop" }
        let _: Bool? = await js("openChat('Ana'); true")
        await model.sendDraft(invite?.id ?? UUID())
        let inviteSent: [String] = await js("chatShelfTest.sent") ?? []
        report.check("a draft for a new chat shown by name keeps its number, and Send opens the chat by that number",
                     invite?.chat == "Pet Shop" && invite?.number == "+50661554517" && inviteSent == ["Hola Pet Shop"]
                     && model.drafts.isEmpty && model.draftProblems.isEmpty,
                     "\(String(describing: invite)) \(inviteSent) \(model.draftProblems)")
        // The same chat once it is in the list (John wrote in it): the name opens it but can't show the number, so Send goes by the number.
        _ = await draft("+506 6155 4517", "Second")
        let listed = model.drafts.first { $0.chat == "Pet Shop" }
        let _: Bool? = await js("document.querySelector('#main footer [contenteditable]').textContent = 'From John'; send(); true")
        await model.sendDraft(listed?.id ?? UUID())
        let listedSent: [String] = await js("chatShelfTest.sent") ?? []
        report.check("a draft whose chat is listed by name but shows no number still sends, by its number",
                     listed?.number == "+50661554517" && listedSent == ["Second"] && model.drafts.isEmpty && model.draftProblems.isEmpty,
                     "\(String(describing: listed)) \(listedSent) \(model.draftProblems)")
        model.select(account.id)
        report.check("choosing an account leaves the Drafts page", !model.showingDrafts)
    }

    /// Reply from a notification: typed into that chat's box (never sent), refused when the box already has text.
    static func checkNotificationReply(_ model: ShelfModel, _ report: inout Report) async {
        let id = model.accounts[1].id
        let marked = model.notifier.posted.first { $0.kind == .message } != nil && Notifier.replyAction.title == "Reply"
            && !model.notifier.posted.contains { $0.kind == .message && $0.notice.tag == "signed-out" }
        // An agent's request already in line finishes before the reply is typed.
        let agentFirst = Task { await AgentRouter.oneAtATime { () async -> Date in
            try? await Task.sleep(nanoseconds: 500_000_000)
            return Date()
        } }
        await Task.yield()
        let typed = await model.replyFromNotification("Yes, it's yours.\nSaturday 9am", chat: "Ana", in: id)
        let typedAt = Date(), agentDone = await agentFirst.value
        let box = try? await model.pages[id]?.webView.evaluateJavaScript("chatShelfTest.draft()") as? String
        report.check("a reply from a notification goes into that chat's box and shows that account", marked && typed
                     && box == "Yes, it's yours.\nSaturday 9am" && model.state.book.selectedID == id, "\(typed) \(box ?? "nil")")
        report.check("a reply from a notification waits its turn behind agents", typedAt > agentDone, "\(typedAt) \(agentDone)")
        let postedBefore = model.notifier.posted.count
        let again = await model.replyFromNotification("Other", chat: "Ana", in: id)
        let kept = try? await model.pages[id]?.webView.evaluateJavaScript("chatShelfTest.draft()") as? String
        report.check("a reply from a notification never replaces text already in the box, and says so", !again
                     && kept == "Yes, it's yours.\nSaturday 9am" && model.notifier.posted.count == postedBefore + 1
                     && model.notifier.posted.last?.notice.title == "Your reply wasn't typed into Ana", "\(again) \(kept ?? "nil")")
        // A page still loading gets time: the reply is typed once the chat list shows.
        let webView = model.pages[id]?.webView
        _ = try? await webView?.evaluateJavaScript("""
            document.querySelector('#main footer [contenteditable]').textContent = ''; document.getElementById('pane-side').id = 'pane-side-hidden'; 0
            """)
        async let late = model.replyFromNotification("Later", chat: "Ana", in: id)
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        _ = try? await webView?.evaluateJavaScript("chatShelfTest.signIn()")
        let lateTyped = await late
        let lateBox = try? await webView?.evaluateJavaScript("chatShelfTest.draft()") as? String
        report.check("a reply from a notification waits for a page that is still loading", lateTyped && lateBox == "Later", "\(lateTyped) \(lateBox ?? "nil")")

        // A chatshelf:// link from Playa Pages' admin page: only signed with the shared key, not expired, only that account;
        // then straight into the chat by number, never sent, never the clipboard, and in Agent Activity. Anything else is
        // ignored without a word. The test account is renamed for it; the key lives in the test run's own folder.
        let realName = model.accounts[1].name
        try? model.rename(id, to: ShelfModel.linkAccount)
        let key = String(repeating: "5e1f", count: 16)
        try? model.file.saveLinkKey(key)
        let exp = Int(Date().timeIntervalSince1970) + 900
        func signed(_ account: String, _ phone: String, _ text: String, exp: Int = exp, sig: String? = nil) -> URL {
            let mark = sig ?? WebAddress.linkSignature(key: key, account: account, phone: phone, text: text, exp: exp)
            let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?"))
            return URL(string: "chatshelf://chat?account=\(account.addingPercentEncoding(withAllowedCharacters: allowed)!)&phone=\(phone)"
                       + "&text=\(text.addingPercentEncoding(withAllowedCharacters: allowed)!)&exp=\(exp)&sig=\(mark)")!
        }
        _ = try? await webView?.evaluateJavaScript("document.querySelector('#main footer [contenteditable]').textContent = ''; 0")
        model.select(model.accounts[0].id)
        let quietPosted = model.notifier.posted.count
        var ignored: [String] = []
        for url in [URL(string: "chatshelf://chat?account=Playa%20Pages&phone=50687349268&text=Hi")!,           // unsigned
                    signed(ShelfModel.linkAccount, "50687349268", "Hi", sig: String(repeating: "0", count: 64)),   // badly signed
                    signed(ShelfModel.linkAccount, "50687349268", "Hi", exp: exp - 3600),                            // expired
                    signed(model.accounts[0].name, "50687349268", "Hi")] {                                         // another account
            if await model.openChatLink(url) { ignored.append("opened \(url)") }
            ignored.append(model.activity.first?.what ?? "")
        }
        let quietBox = try? await webView?.evaluateJavaScript("chatShelfTest.draft()") as? String
        report.check("a chatshelf:// link unsigned, badly signed, expired or for another account is ignored without a word and noted in Agent Activity",
                     ignored == ["Ignored an unsigned link", "Ignored a link with a wrong signature", "Ignored an expired link",
                                 "Ignored a link for \"\(model.accounts[0].name)\""]
                     && quietBox == "" && model.notifier.posted.count == quietPosted && model.state.book.selectedID == model.accounts[0].id,
                     "\(ignored) \(quietBox ?? "nil")")
        let linked = await model.openChatLink(signed("playa pages", "50687349268", "Hola\nHi + bye"))
        let linkBox = try? await webView?.evaluateJavaScript("chatShelfTest.draft()") as? String
        let sentAfter = (try? await webView?.evaluateJavaScript("chatShelfTest.sent.length")) as? Int
        report.check("a signed chatshelf:// link shows the account, opens the chat by number and types the text straight away, nothing sent",
                     linked && linkBox == "Hola\nHi + bye" && model.state.book.selectedID == id && sentAfter == 0
                     && model.activity.first?.agent == "Chat Shelf link" && model.activity.first?.what == "Typed a message into +506 8734 9268 from a link, not sent",
                     "\(linked) \(linkBox ?? "nil") sent \(String(describing: sentAfter))")
        // A link whose text can't be typed (the box has text) never goes on the clipboard.
        let linkPostedBefore = model.notifier.posted.count
        _ = await model.openChatLink(signed(ShelfModel.linkAccount, "50687349268", "Other"))
        report.check("a signed chatshelf:// link that can't type says so without the clipboard", model.notifier.posted.count == linkPostedBefore + 1
                     && model.notifier.posted.last?.notice.body == "The message box already has text."
                     && model.activity.first?.what == "Couldn't type a link's message into +506 8734 9268", "\(model.notifier.posted.last?.notice.body ?? "")")
        _ = try? await webView?.evaluateJavaScript("document.querySelector('#main footer [contenteditable]').textContent = ''; 0")
        model.select(model.accounts[0].id)
        let onlyOpened = await model.openChatLink(signed(ShelfModel.linkAccount, "50688882222", ""))
        var openNow: String?
        if let webView { openNow = (try? await ChatReader.run("list", on: webView))?["open"] as? String }
        let emptyBox = try? await webView?.evaluateJavaScript("chatShelfTest.draft()") as? String
        report.check("a signed chatshelf:// link with no text only opens the chat in its account, nothing typed",
                     onlyOpened && openNow == "Leo Surf" && emptyBox == "" && model.state.book.selectedID == id,
                     "\(onlyOpened) \(openNow ?? "nil") \(emptyBox ?? "nil")")
        // Clicked on the Admin page, a chatshelf:// link is handed to the app's own link handling (AppDelegate in the real app),
        // the admin page stays put, and the signed link switches to that chat in place.
        var handed: [String] = []
        model.openLinks = { handed += $0.map(\.absoluteString) }
        model.select(model.accounts[0].id)
        model.showAdmin()
        let adminLink = signed(ShelfModel.linkAccount, "50688882222", "")
        _ = try? await model.admin.webView.evaluateJavaScript("location.href = '\(adminLink.absoluteString)'; 0")
        let handedOver = await waitUntil { handed == [adminLink.absoluteString] }
        var switched = false
        if handedOver { switched = await model.openChatLink(adminLink) }
        model.openLinks = nil
        report.check("a chatshelf:// link clicked on the Admin page goes through the app's link handling and switches to that chat in place",
                     handedOver && switched && !model.showingAdmin && model.state.book.selectedID == id
                     && model.admin.webView.url?.host == "playapages.com", "\(handed) \(switched) \(model.admin.webView.url?.absoluteString ?? "nil")")
        // A link shows Chat Shelf (no keyboard) at once, before its turn behind an agent and before anything is typed.
        var shownAt: Date?
        let shown = NotificationCenter.default.addObserver(forName: .chatShelfShowWindow, object: nil, queue: nil) { note in
            if note.userInfo?["noKeyboard"] != nil, shownAt == nil { shownAt = Date() }
        }
        model.select(model.accounts[0].id)
        let agentBusy = Task { await AgentRouter.oneAtATime { () async -> Date in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            return Date()
        } }
        await Task.yield()
        let clickedAt = Date()
        _ = await model.openChatLink(signed(ShelfModel.linkAccount, "50688882222", ""))
        let agentDoneAt = await agentBusy.value
        NotificationCenter.default.removeObserver(shown)
        report.check("a signed chatshelf:// link shows Chat Shelf right away, before waiting behind an agent",
                     (shownAt.map { $0.timeIntervalSince(clickedAt) < 0.5 && $0 < agentDoneAt } ?? false) && model.state.book.selectedID == id,
                     "\(String(describing: shownAt)) \(clickedAt) \(agentDoneAt)")
        // The link key is write-once for agents: set only when none is there, refused (and noted) after, never read back,
        // never over MCP. Only John's Forget Link Key in Settings clears it.
        let keyCommand = AgentCommands.all.first { $0.name == "links key set" }
        let newKey = String(repeating: "ab", count: 32)
        var replaceRefused = false
        do { _ = try await keyCommand?.run(Args(values: ["key": newKey]), model) } catch { replaceRefused = (error as? AgentError)?.code == "refused" }
        let refusedNoted = model.activity.first?.what == "Refused to replace the key for chatshelf:// links"
        model.forgetLinkKey()
        let setResult = try? await keyCommand?.run(Args(values: ["key": newKey]), model) as? JSONObject
        var shortRefused = false
        model.forgetLinkKey()
        do { _ = try await keyCommand?.run(Args(values: ["key": "abc"]), model) } catch { shortRefused = true }
        report.check("links key set refuses to replace a key and notes it; after John's Forget Link Key it sets one, owner-only, and refuses a short one",
                     replaceRefused && refusedNoted && setResult?.keys.sorted() == ["set"] && shortRefused && model.file.loadLinkKey() == nil
                     && model.activity.first?.what == "Forgot the key for chatshelf:// links", "\(replaceRefused) \(refusedNoted) \(String(describing: setResult))")
        _ = try? await keyCommand?.run(Args(values: ["key": newKey]), model)
        report.check("the link key file is readable by its owner only", model.file.loadLinkKey() == newKey
                     && (try? FileManager.default.attributesOfItem(atPath: model.file.linkKeyURL.path)[.posixPermissions] as? Int) == 0o600)
        report.check("links key set is not offered over MCP, and no command reads the key back",
                     keyCommand?.mcp == false && !AgentCommands.all.filter(\.mcp).contains { $0.name.contains("key") }
                     && AgentCommands.all.filter { $0.name.contains("key") }.map(\.name) == ["links key set"])
        try? model.rename(id, to: realName)
    }

    /// The Admin item: playapages.com/admin in its own saved store, its waiting count from the title, and where its links go.
    static func checkAdmin(_ model: ShelfModel, _ report: inout Report) async {
        let admin = model.admin
        let store = admin.webView.configuration.websiteDataStore
        report.check("the Admin page has its own saved data store, not the default or an account's",
                     store.isPersistent && store !== WKWebsiteDataStore.default() && store.identifier == admin.storeID
                     && admin.storeID != AdminPage.realStoreID && !model.accounts.contains { $0.dataStoreID == admin.storeID })
        let counted = await waitUntil { model.adminWaiting == 2 }
        _ = try? await admin.webView.evaluateJavaScript("document.title = '(5) Admin'; 0")
        let followed = await waitUntil { model.adminWaiting == 5 }
        _ = try? await admin.webView.evaluateJavaScript("document.title = 'Admin'; 0")
        let cleared = await waitUntil { model.adminWaiting == 0 }
        report.check("the Admin icon's count follows the page title \"(n) Admin\"", counted && followed && cleared, "\(model.adminWaiting)")
        report.check("the Admin subtitle shows the host of the page really shown", model.adminHost == "playapages.com", model.adminHost)
        // A page sent to a data: or blob: address never shows under the playapages.com title (it could ask for the password).
        _ = try? await admin.webView.evaluateJavaScript("""
            location.href = 'data:text/html,<title>(9) Admin</title>'; 0
            """)
        let spoofed = await waitUntil(seconds: 2) { model.adminWaiting == 9 || admin.webView.url?.scheme != "https" }
        _ = try? await admin.webView.evaluateJavaScript("location.href = URL.createObjectURL(new Blob(['x'], {type: 'text/html'})); 0")
        let blobbed = await waitUntil(seconds: 2) { admin.webView.url?.scheme != "https" }
        report.check("the Admin pane refuses top-level data: and blob: pages", !spoofed && !blobbed && model.adminHost == "playapages.com",
                     admin.webView.url?.absoluteString ?? "nil")
        // Off the admin page (a listing's link) the Admin icon and Reload go back to /admin; a failed load offers Try Again.
        admin.load()
        _ = await waitUntil { model.adminWaiting == 2 }
        admin.webView.loadHTMLString("<title>Listing</title>", baseURL: URL(string: "https://playapages.com/l/ana")!)
        let onListing = await waitUntil { admin.webView.url?.path == "/l/ana" && model.adminHost == "playapages.com" }
        let kept = model.adminWaiting == 2
        model.showAdmin()
        let backHome = await waitUntil { admin.webView.url?.path == "/admin" && model.adminWaiting == 2 }
        admin.webView.loadHTMLString("<title>Listing</title>", baseURL: URL(string: "https://playapages.com/l/ana")!)
        _ = await waitUntil { admin.webView.url?.path == "/l/ana" }
        model.select(model.accounts[0].id)
        let backOnLeave = await waitUntil { admin.webView.url?.path == "/admin" }
        model.showAdmin()
        // Offline is acted out by WebKit's own failure call, so the test never reaches the real site.
        admin.webView(admin.webView, didFailProvisionalNavigation: nil, withError: URLError(.notConnectedToInternet))
        let failed = model.adminFailed
        admin.reload()
        let recovered = await waitUntil { !model.adminFailed && model.adminWaiting == 2 }
        report.check("on a listing page the Admin badge keeps its count; the icon, leaving Admin and Reload go back to /admin; a failed load is flagged until Try Again",
                     onListing && kept && backHome && backOnLeave && failed && recovered,
                     "\(onListing) \(kept) \(backHome) \(backOnLeave) \(failed) \(recovered)")
        model.select(model.accounts[0].id)
        let allows = { (link: String, main: Bool, first: Bool) in AdminPage.allows(URL(string: link)!, mainFrame: main, firstLoad: first) }
        report.check("about:blank loads in the Admin pane only before its first page; frames only from Playa Pages or about:",
                     allows("about:blank", true, true) && !allows("about:blank", true, false) && !allows("about:srcdoc", true, true)
                     && allows("about:srcdoc", false, false) && allows("https://playapages.com/x", false, false)
                     && !allows("https://example.org/", false, false) && !allows("data:text/html,x", false, false)
                     && !allows("blob:https://playapages.com/1", true, false) && !allows("http://playapages.com/admin", true, false))
        report.check("only Playa Pages' own https page may open an are-you-sure or notice box on the Admin pane",
                     AdminPage.trusted(scheme: "https", host: "playapages.com", port: 0) && AdminPage.trusted(scheme: "https", host: "PlayaPages.com", port: 443)
                     && !AdminPage.trusted(scheme: "http", host: "playapages.com", port: 0) && !AdminPage.trusted(scheme: "data", host: "", port: 0)
                     && !AdminPage.trusted(scheme: "https", host: "playapages.com", port: 8443)
                     && !AdminPage.trusted(scheme: "https", host: "playapages.com.example.org", port: 0) && !AdminPage.trusted(scheme: "", host: "", port: 0))
        model.select(model.accounts[0].id)
        model.showAdmin()
        let shown = model.showingAdmin && !model.showingDrafts
        model.showDrafts()
        let toDrafts = !model.showingAdmin && model.showingDrafts
        model.showAdmin()
        model.select(model.accounts[0].id)
        report.check("Admin shows in place; Drafts or an account leave it", shown && toDrafts && !model.showingAdmin && !model.showingDrafts)
        let route = { (link: String) in AdminPage.route(URL(string: link)!) }
        report.check("on the Admin page Playa Pages stays, chatshelf:// goes to the app, other sites to the browser, anything else nowhere",
                     route("https://playapages.com/admin") == .stay && route("https://PlayaPages.com/l/ana") == .stay
                     && route("chatshelf://chat?phone=1") == .chatLink && route("https://wa.me/50688882222") == .browser
                     && route("https://playapages.com.example.org/admin") == .browser && route("http://playapages.com/admin") == .browser
                     && route("mailto:a@b.c") == .browser && route("file:///etc/hosts") == .ignore
                     && route("data:text/html,x") == .ignore && route("blob:https://playapages.com/1") == .ignore && route("about:blank") == .ignore
                     && route("https://playapages.com:8443/admin") == .browser)
    }

    /// Agent Activity keeps 7 days, newest first, in the test run's own folder.
    static func checkActivityLog(_ model: ShelfModel, _ report: inout Report) {
        let now = Date()
        model.logActivity(agent: "Audrey", what: "Old", account: "All accounts", at: now.addingTimeInterval(-8 * 24 * 3600))
        model.logActivity(agent: "Audrey", what: "Turned Quiet off", account: "All accounts", at: now.addingTimeInterval(-3600))
        let saved = model.file.loadActivity()
        report.check("Agent Activity drops entries older than 7 days and stays newest first, in the test's own file",
                     !model.activity.contains { $0.what == "Old" } && saved == model.activity
                     && model.activity.map(\.time) == model.activity.map(\.time).sorted(by: >)
                     && model.file.activityURL.path.hasPrefix(model.file.directory.path)
                     && model.file.directory != ShelfFile.standard().directory
                     && ActivityLog.agentName("claude-code") == "Claude" && ActivityLog.agentName(nil) == "Agent"
                     && ActivityLog.agentName("audrey") == "Audrey", "\(model.activity.map(\.what))")
        let lists = (0..<1005).map { ActivityEntry(time: now.addingTimeInterval(Double(-$0)), agent: "Audrey", what: ActivityLog.listed, account: "") }
        let read = ActivityEntry(time: now.addingTimeInterval(-5000), agent: "Audrey", what: "Read the chat with Ana", account: "")
        let capped = ActivityLog.pruned((lists + [read]).shuffled(), now: now)
        report.check("Agent Activity keeps only the newest 1,000 Listed chats lines and every read or reply line",
                     capped.count == 1001 && capped.first?.time == now && capped.last == read
                     && capped.filter { $0.what == ActivityLog.listed }.last?.time == now.addingTimeInterval(-999), "\(capped.count)")
    }

    /// A file dragged in from Finder reaches the page (WebKit's own drop handling), with its contents readable.
    static func checkFileDrop(_ model: ShelfModel, _ report: inout Report) async {
        guard let account = model.selected, let webView = model.pages[account.id]?.webView else { return report.check("file drop", false) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-drop-\(UUID().uuidString.prefix(6)).txt")
        try? "dropped hello".write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        let window = ShelfWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.allowsOffscreen = true
        window.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        window.contentView = holder
        webView.removeFromSuperview()
        webView.frame = holder.bounds
        webView.isHidden = false
        holder.addSubview(webView)
        window.orderFrontRegardless()
        let drag = FakeDrag(file: file, window: window, at: NSPoint(x: 300, y: 200))
        _ = webView.draggingEntered(drag)
        for _ in 0..<5 {
            _ = webView.draggingUpdated(drag)
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let accepted = webView.prepareForDragOperation(drag) && webView.performDragOperation(drag)
        webView.concludeDragOperation(drag)
        var text = ""
        for _ in 0..<40 where text != "dropped hello" {
            text = (try? await webView.evaluateJavaScript("chatShelfTest.droppedText") as? String) ?? ""
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        let name = (try? await webView.evaluateJavaScript("chatShelfTest.dropped") as? String) ?? ""
        report.check("a file dragged in from Finder reaches the page and can be read", accepted && name == file.lastPathComponent
                     && text == "dropped hello", "accepted \(accepted) name \(name) text \(text)")
        window.orderOut(nil)
        webView.removeFromSuperview()
        window.contentView = nil
    }

    /// Makes fresh pages for every account (so fake counts apply) and waits for them to load.
    static func reopen(_ model: ShelfModel) async {
        for account in model.accounts { model.forgetPage(account.id) }
        for account in model.accounts { model.page(for: account) }
        _ = await waitUntil { model.accounts.allSatisfy { (model.pages[$0.id]?.loads ?? 0) > 0 } }
    }

    static func storeIdentifiers() async -> [UUID] {
        await withCheckedContinuation { done in
            WKWebsiteDataStore.fetchAllDataStoreIdentifiers { done.resume(returning: $0) }
        }
    }

    static func waitUntil(seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return condition()
    }
}

/// A Finder drag of one file, on a private pasteboard, for the drop self-test.
final class FakeDrag: NSObject, NSDraggingInfo {
    private let pasteboard = NSPasteboard(name: NSPasteboard.Name("ChatShelfSelfTestDrag-\(UUID().uuidString)"))
    private let window: NSWindow
    private let point: NSPoint

    init(file: URL, window: NSWindow, at point: NSPoint) {
        self.window = window
        self.point = point
        pasteboard.clearContents()
        pasteboard.writeObjects([file as NSURL])
    }

    deinit { pasteboard.releaseGlobally() }

    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .generic] }
    var draggingLocation: NSPoint { point }
    var draggedImageLocation: NSPoint { point }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}
