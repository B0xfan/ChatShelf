import AppKit
import SwiftUI
import WebKit

/// Screenshot mode: `ChatShelf.app/Contents/MacOS/ChatShelf --shots <dir>`.
/// Renders every main-window state in light and dark from a window kept off screen, with the
/// mockup's made-up accounts on fake local pages. Nothing appears on the person's screen, and no
/// screen-recording permission is used: the app draws its own window into an image.
@MainActor
enum Shots {
    static let size = NSSize(width: 1200, height: 708)

    static func run(into dir: URL) async -> [URL] {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let model = ShelfModel(mode: .test, file: RunMode.testFile(), notifier: Notifier(live: false))
        model.updatesDock = false
        let toolbar = PlainToolbarDelegate(model: model)
        let window = ShelfWindow.make(model: model, toolbarDelegate: toolbar, frame: NSRect(origin: .zero, size: size))
        window.allowsOffscreen = true
        window.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
        window.orderFrontRegardless()
        var written: [URL] = []
        let looks: [(String, NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]

        for (look, name) in looks {
            window.appearance = NSAppearance(named: name)
            await settle(window)
            written += await save("empty-\(look)", window, model, dir)
        }

        // One account on its own, before the other three are added.
        if let first = try? model.addAccount(name: "Home", kind: .personal) {
            for (look, name) in looks {
                window.appearance = NSAppearance(named: name)
                model.select(first.id)
                await settle(window)
                written += await save("one-account-\(look)", window, model, dir)
            }
            await model.remove(first.id)
        }

        guard let ids = try? await SelfTest.addSamples(to: model), ids.count == 4 else {
            await finish(model, window)
            return written
        }
        _ = await SelfTest.waitUntil { model.totalUnread == 11 }
        // Agent Activity rows from the mockup, at today's 09:15 to 10:42.
        let today = Calendar.current.startOfDay(for: Date())
        for (minute, agent, what, account) in [(555, "Audrey", "Turned Quiet off", "All accounts"), (640, "Claude", "Listed unread chats", "Surf Shop"),
                                               (641, "Claude", "Read the chat with Maria", "Surf Shop"),
                                               (642, "Claude", "Typed a reply in Maria · waiting for you to press Send", "Surf Shop")] {
            model.logActivity(agent: agent, what: what, account: account, at: today.addingTimeInterval(Double(minute) * 60))
        }

        for (look, name) in looks {
            window.appearance = NSAppearance(named: name)
            model.select(ids[0])
            await settle(window)
            written += await save("accounts-\(look)", window, model, dir)

            // The Drafts page with the mockup's three kinds of draft: plain, with the helper's note, and one they wrote again after.
            let at = { (minute: Double) in today.addingTimeInterval(minute * 60) }
            model.setDrafts([
                Draft(time: at(906), account: ids[0], chat: "Maria", text: "Yes! Two boards are set aside for Saturday, 8 to 12. See you then.",
                      theirText: "Can I rent two boards for Saturday morning?", theirTime: "15:05", agent: "Claude"),
                Draft(time: at(899), account: ids[1], chat: "Casa Verde", text: "¡Recibido! Ya tengo su código. Le confirmo en un rato.",
                      english: "Got it! I have your code. I'll confirm in a bit.", theirText: "DY3VDA", theirTime: "14:58",
                      note: "Claim code DY3VDA. Approve it in the admin page first, then send this.",
                      noteLink: URL(string: "https://playapages.com/admin"), agent: "Claude"),
                Draft(time: at(895), account: ids[1], chat: "Limpiezas Sol", text: "Ya está, no tiene que hacer nada más. En un rato le mando el enlace para entrar.",
                      english: "You're all set, nothing else to do. I'll send you the sign-in link shortly.",
                      theirText: "No entiendo qué tengo que hacer con el código", theirEnglish: "I don't understand what I have to do with the code",
                      theirTime: "14:57", agent: "Claude", stale: true),
            ])
            model.showingDrafts = true // not showDrafts(): its check reads the fake pages, which have none of these chats
            await settle(window)
            written += await save("drafts-\(look)", window, model, dir)
            model.setDrafts([])
            await settle(window)
            written += await save("drafts-empty-\(look)", window, model, dir)
            model.select(ids[0])

            // Signed out: Home's page shows WhatsApp's QR code (a stand-in on the fake page).
            if let page = model.pages[ids[0]] {
                _ = try? await page.webView.evaluateJavaScript("chatShelfTest.signOut()")
                _ = await SelfTest.waitUntil { model.signedOut.contains(ids[0]) }
                await settle(window)
                written += await save("signed-out-\(look)", window, model, dir)
                _ = try? await page.webView.evaluateJavaScript("chatShelfTest.signIn()")
                _ = await SelfTest.waitUntil { !model.signedOut.contains(ids[0]) }
            }

            // Surf Shop muted: gray count and the crossed-out bell.
            model.setMuted(ids[1], true)
            await settle(window)
            written += await save("muted-\(look)", window, model, dir)
            model.setMuted(ids[1], false)

            // All six colors side by side, with two extra accounts for the last two.
            let extra = [try? model.addAccount(name: "Studio", kind: .business), try? model.addAccount(name: "Café", kind: .personal)].compactMap { $0 }
            for (id, color) in zip(ids + extra.map(\.id), AccountColor.allCases) { model.setColor(id, color) }
            model.select(ids[0])
            await settle(window)
            written += await save("colors-\(look)", window, model, dir)
            for id in ids { model.setColor(id, nil) }
            for account in extra { await model.remove(account.id) }

            model.addPreset = (.business, "Client work")
            model.sheet = .add
            await settle(window, waitForSheet: true)
            written += await save("add-sheet-\(look)", window, model, dir)
            await closeSheet(model, window)

            model.select(ids[1])
            _ = try? await model.pages[ids[2]]?.webView.evaluateJavaScript("chatShelfTest.setUnread(12)")
            _ = await SelfTest.waitUntil { model.unreadCount(ids[2]) == 12 }
            await settle(window)
            written += await save("unread-badges-\(look)", window, model, dir)
            _ = try? await model.pages[ids[2]]?.webView.evaluateJavaScript("chatShelfTest.setUnread(2)")
            _ = await SelfTest.waitUntil { model.unreadCount(ids[2]) == 2 }

            // A page whose very first load fails, as it would with no internet.
            model.select(ids[3])
            model.forgetPage(ids[3])
            if let account = model.state.book.account(ids[3]) {
                model.page(for: account).loadUnreachableForTest()
                _ = await SelfTest.waitUntil { model.failedLoads.contains(ids[3]) }
                await settle(window)
                written += await save("load-failed-\(look)", window, model, dir)
                model.forgetPage(ids[3])
                model.page(for: account)
            }

            // Hide Chats: the page blurred, names and counts still showing.
            model.select(ids[1])
            model.chatsHidden = true
            await settle(window)
            try? await Task.sleep(nanoseconds: 600_000_000) // the blurred picture of the page
            written += await save("chats-hidden-\(look)", window, model, dir)
            model.chatsHidden = false

            // Each Settings tab, in its own window.
            let settings = SettingsWindow.make(model: model)
            settings.allowsOffscreen = true
            settings.appearance = NSAppearance(named: name)
            settings.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            settings.orderFrontRegardless()
            for (index, tab) in SettingsTab.allCases.enumerated() {
                (settings.contentViewController as? NSTabViewController)?.selectedTabViewItemIndex = index
                await settle(settings)
                written += await save("settings-\(tab.rawValue)-\(look)", settings, model, dir)
            }
            settings.orderOut(nil)

            let activity = AgentActivityWindow.make(model: model)
            activity.allowsOffscreen = true
            activity.appearance = NSAppearance(named: name)
            activity.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            activity.orderFrontRegardless()
            await settle(activity)
            written += await save("agent-activity-\(look)", activity, model, dir)
            activity.orderOut(nil)

            model.select(ids[0])
            model.setQuiet(true)
            await settle(window)
            written += await save("quiet-on-\(look)", window, model, dir)
            written += renderQuietButton(model, look: look, dark: name == .darkAqua, dir)
            model.setQuiet(false)

            model.sheet = .rename(ids[0])
            await settle(window, waitForSheet: true)
            written += await save("rename-sheet-\(look)", window, model, dir)
            await closeSheet(model, window)

            model.removing = model.state.book.account(ids[3])
            await settle(window, waitForSheet: true)
            written += await save("remove-confirm-\(look)", window, model, dir)
            model.removing = nil
            _ = await SelfTest.waitUntil { window.attachedSheet == nil }
        }
        await finish(model, window)
        return written
    }

    /// The Quiet button drawn on its own, so the toolbar shot can be told apart from the button itself.
    private static func renderQuietButton(_ model: ShelfModel, look: String, dark: Bool, _ dir: URL) -> [URL] {
        let view = QuietButton(model: model)
            .padding(12)
            .background(dark ? Color(white: 0.14) : Color.white)
            .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return [] }
        let url = dir.appendingPathComponent("quiet-button-on-\(look).png")
        do { try png.write(to: url); return [url] } catch { return [] }
    }

    private static func finish(_ model: ShelfModel, _ window: ShelfWindow) async {
        window.orderOut(nil)
        window.contentView = nil
        await model.cleanUpTestRun()
    }

    private static func closeSheet(_ model: ShelfModel, _ window: NSWindow) async {
        model.sheet = nil
        model.addPreset = nil
        _ = await SelfTest.waitUntil { window.attachedSheet == nil }
        await settle(window)
    }

    private static func settle(_ window: NSWindow, waitForSheet: Bool = false) async {
        if waitForSheet { _ = await SelfTest.waitUntil { window.attachedSheet != nil } }
        // Let SwiftUI, the page and any sheet animation finish.
        try? await Task.sleep(nanoseconds: 900_000_000)
        window.contentView?.superview?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
    }

    private static func save(_ name: String, _ window: NSWindow, _ model: ShelfModel, _ dir: URL) async -> [URL] {
        guard let rep = await capture(window, model: model), let data = rep.representation(using: .png, properties: [:]) else {
            print("SHOT failed \(name)")
            return []
        }
        let url = dir.appendingPathComponent("\(name).png")
        do {
            try data.write(to: url)
            return [url]
        } catch {
            print("SHOT couldn't write \(name): \(error.localizedDescription)")
            return []
        }
    }

    /// Draws the window frame (title bar and toolbar included), then the web page (unless it failed and the message covers it), then any sheet.
    static func capture(_ window: NSWindow, model: ShelfModel) async -> NSBitmapImageRep? {
        guard let frameView = window.contentView?.superview else { return nil }
        var pageImage: NSImage?
        var pageRect = NSRect.zero
        if let account = model.selected, !model.failedLoads.contains(account.id), !model.chatsHidden, !model.showingDrafts, let webView = model.pages[account.id]?.webView, webView.window === window {
            pageImage = try? await webView.takeSnapshot(configuration: nil)
            pageRect = webView.convert(webView.bounds, to: frameView)
        }
        var sheetImage: NSImage?
        var sheetRect = NSRect.zero
        if let sheet = window.attachedSheet, let sheetView = sheet.contentView?.superview,
           let sheetRep = sheetView.bitmapImageRepForCachingDisplay(in: sheetView.bounds) {
            sheetView.cacheDisplay(in: sheetView.bounds, to: sheetRep)
            let image = NSImage(size: sheetView.bounds.size)
            image.addRepresentation(sheetRep)
            sheetImage = image
            sheetRect = NSRect(x: sheet.frame.minX - window.frame.minX, y: sheet.frame.minY - window.frame.minY,
                               width: sheet.frame.width, height: sheet.frame.height)
        }
        let bounds = frameView.bounds
        guard let rep = frameView.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        frameView.cacheDisplay(in: bounds, to: rep)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        pageImage?.draw(in: pageRect)
        if let sheetImage {
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 24
            shadow.shadowOffset = NSSize(width: 0, height: -8)
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
            shadow.set()
            sheetImage.draw(in: sheetRect)
        }
        NSGraphicsContext.current?.flushGraphics()
        return rep
    }
}
