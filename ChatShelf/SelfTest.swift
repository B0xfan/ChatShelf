import AppKit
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

        // Saved list
        model.select(ids[1])
        model.setQuiet(true)
        let saved = ShelfFile(directory: model.file.directory).load()
        report.check("account list, last account and Quiet are saved", saved == model.state && saved.book.selectedID == ids[1] && saved.quiet)
        model.setQuiet(false)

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

        // Navigation stays on WhatsApp
        report.check("only WhatsApp Web stays in the window", WebAddress.staysInApp(WebAddress.whatsApp)
                     && !WebAddress.staysInApp(URL(string: "https://example.com/")!))

        let remaining = model.accounts.map(\.dataStoreID)
        await model.cleanUpTestRun()
        let after = await storeIdentifiers()
        report.check("test stores and file cleaned up", remaining.allSatisfy { !after.contains($0) }
                     && !FileManager.default.fileExists(atPath: model.file.directory.path))
        return report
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
