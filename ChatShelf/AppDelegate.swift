import AppKit
import Combine
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSToolbarDelegate, NSWindowDelegate {
    private static var keep: AppDelegate?

    static func main() {
        // With a command after its name, the binary is the agent command line instead of the app.
        if let code = AgentCLI.runIfRequested() { exit(code) }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        keep = delegate
        app.delegate = delegate
        app.run()
    }

    private(set) var model: ShelfModel!
    private(set) var window: ShelfWindow!
    private let accountMenu = NSMenu(title: "Account")
    private var settingsWindow: ShelfWindow?
    private var activityWindow: ShelfWindow?
    private var menuBarIcon: MenuBarIcon?
    private let globalShortcut = GlobalShortcut()
    private var shortcutWatch: AnyCancellable?
    /// chatshelf:// links that arrived before the window was ready.
    private var waitingLinks: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--selftest") {
            NSApp.setActivationPolicy(.accessory)
            Task { @MainActor in
                let report = await SelfTest.run()
                print(report.text)
                exit(report.passed ? 0 : 1)
            }
            return
        }
        if let index = arguments.firstIndex(of: "--shots") {
            NSApp.setActivationPolicy(.accessory)
            let dir = arguments.indices.contains(index + 1) ? arguments[index + 1] : NSTemporaryDirectory() + "ChatShelf-shots"
            Task { @MainActor in
                let written = await Shots.run(into: URL(fileURLWithPath: dir, isDirectory: true))
                print("SHOTS \(written.count) written to \(dir)")
                exit(written.isEmpty ? 1 : 0)
            }
            return
        }
        // Unit tests make their own models; the host app just stays out of the way.
        if RunMode.isUnitTestHost {
            NSApp.setActivationPolicy(.accessory)
            return
        }

        // One copy only: two would share the same logins and fight over the agent door.
        let me = NSRunningApplication.current
        if let other = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            // Only a copy with a window counts: a running self-test or unit-test copy has none.
            .first(where: { $0 != me && $0.activationPolicy == .regular }) {
            if !waitingLinks.isEmpty, let app = other.bundleURL {   // a link that started this copy goes to the running one
                NSWorkspace.shared.open(waitingLinks, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, _ in exit(0) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { exit(0) }
                return
            }
            other.activate()
            exit(0)
        }
        let atLogin = LaunchKind.atLogin
        model = ShelfModel(mode: .real, file: .standard(), notifier: Notifier(live: true))
        NSApp.mainMenu = makeMainMenu()
        window = ShelfWindow.make(model: model, toolbarDelegate: self)
        window.delegate = self
        window.setFrameAutosaveName("ChatShelfMain")
        // Opened at login: stay out of the way. Pages, notifications and the Dock count still run; the Dock icon shows the window.
        if !atLogin {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        let model = model!
        Task { @MainActor in await model.start() }
        menuBarIcon = MenuBarIcon(model: model) { [weak self] id in
            if let id { self?.model.select(id) }
            self?.showWindow()
        }
        GlobalShortcut.pressed = { [weak self] in self?.toggleFromShortcut() }
        shortcutWatch = model.$state.map(\.shortcut).removeDuplicates().sink { [weak self] shortcut in
            guard let self else { return }
            model.shortcutTaken = !self.globalShortcut.set(shortcut)
        }
        AgentSocket.listen { request in await AgentRouter.handle(request, model: model) }

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.didWake() }
        }
        NotificationCenter.default.addObserver(forName: .chatShelfShowWindow, object: nil, queue: .main) { [weak self] note in
            let page = note.object as? NSView
            MainActor.assumeIsolated {
                self?.showWindow()
                // After a reply from a notification, typing goes to the page, so one Return sends it.
                // Not while chats are hidden: a stray Return mustn't send into a chat nobody can see.
                if let page { self?.window.makeFirstResponder(self?.model.chatsHidden == true ? nil : page) }
            }
        }
        application(NSApp, open: waitingLinks)
        waitingLinks = []
    }

    /// chatshelf://chat?account=…&phone=…&text=… from Playa Pages' admin page: the text goes into that chat's box, never sent.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard model != nil else {
            if !RunMode.isUnitTestHost { waitingLinks += urls }
            return
        }
        linkQueue += urls
        guard !openingLinks else { return }
        // One after another, also across separate link events, so two confirmations or two typings never overlap.
        openingLinks = true
        Task { @MainActor in
            while !linkQueue.isEmpty { await openLink(linkQueue.removeFirst()) }
            openingLinks = false
        }
    }

    private var linkQueue: [URL] = []
    private var openingLinks = false

    private func openLink(_ url: URL) async {
        do {
            try await model.openChatLink(url) { account, phone, text in
                showWindow()
                let alert = NSAlert()
                alert.messageText = text.isEmpty ? "Open the chat with \(phone) in \(account)?"
                    : "Put this message in the chat with \(phone) in \(account)?"
                alert.informativeText = text.isEmpty ? "Nothing is typed." : "\(text)\n\nIt is not sent. You check it and press send yourself."
                alert.addButton(withTitle: "Open")   // the first button is the default: one press of Return
                alert.addButton(withTitle: "Cancel")
                let yes = alert.runModal() == .alertFirstButtonReturn
                window.makeFirstResponder(nil)   // the page never has the keyboard after a link, so a stray Return sends nothing
                return yes
            }
        } catch {
            showWindow()
            let alert = NSAlert()
            alert.messageText = "Chat Shelf didn't open that chat"
            alert.informativeText = (error as? AgentError)?.message ?? error.localizedDescription
            alert.runModal()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWindow() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func showWindow() {
        NSApp.unhide(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The shortcut from anywhere: brings Chat Shelf forward, or hides it when it is already in front.
    private func toggleFromShortcut() {
        if NSApp.isActive, window?.isVisible == true { NSApp.hide(nil) } else { showWindow() }
    }

    // MARK: Toolbar: + and the account title on the left, Quiet on the right, as in the approved mockup

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        ShelfWindow.items
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        ShelfWindow.toolbarItem(id, model: model)
    }

    // MARK: Menus

    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let app = NSMenu(title: "Chat Shelf")
        app.addItem(withTitle: "About Chat Shelf", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(item("Settings…", #selector(showSettings), key: ","))
        app.addItem(.separator())
        app.addItem(item("Quiet", #selector(toggleQuiet), key: "d", modifiers: [.command, .shift]))
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Chat Shelf", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Chat Shelf", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        add(app, to: main)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        add(edit, to: main)

        let view = NSMenu(title: "View")
        let appearance = NSMenu(title: "Appearance")
        for choice in AppearanceChoice.allCases {
            let entry = item(choice.label, #selector(chooseAppearance(_:)))
            entry.representedObject = choice.rawValue
            appearance.addItem(entry)
        }
        let appearanceItem = view.addItem(withTitle: "Appearance", action: nil, keyEquivalent: "")
        appearanceItem.submenu = appearance
        view.addItem(item("Hide Chats", #selector(toggleHideChats), key: "b", modifiers: [.command, .shift]))
        view.addItem(.separator())
        view.addItem(item("Make Text Bigger", #selector(textBigger), key: "+"))
        // ⌘= too, as in Safari, so the key works without Shift.
        let biggerNoShift = item("Make Text Bigger", #selector(textBigger), key: "=")
        biggerNoShift.isHidden = true
        biggerNoShift.allowsKeyEquivalentWhenHidden = true
        view.addItem(biggerNoShift)
        view.addItem(item("Make Text Smaller", #selector(textSmaller), key: "-"))
        view.addItem(item("Actual Size", #selector(textActualSize), key: "0"))
        view.addItem(.separator())
        view.addItem(item("Reload Account", #selector(reloadAccount), key: "r"))
        let fullScreen = view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        add(view, to: main)

        accountMenu.delegate = self
        add(accountMenu, to: main)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(item("Chat Shelf", #selector(showMainWindow)))
        windowMenu.addItem(item("Agent Activity", #selector(showAgentActivity), key: "a", modifiers: [.command, .option]))
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        add(windowMenu, to: main)
        NSApp.windowsMenu = windowMenu
        return main
    }

    /// The Account menu is rebuilt each time it opens, so ⌘1 to ⌘9 follow the sidebar.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === accountMenu, let model else { return }
        menu.removeAllItems()
        menu.addItem(item("Add Account…", #selector(addAccount), key: "n"))
        let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!)), up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        menu.addItem(item("Next Unread Account", #selector(nextUnread), key: down, modifiers: [.command, .option]))
        menu.addItem(item("Previous Unread Account", #selector(previousUnread), key: up, modifiers: [.command, .option]))
        menu.addItem(.separator())
        menu.addItem(item("Rename…", #selector(renameAccount)))
        let kind = model.selected?.kind == .business ? "Mark as Personal" : "Mark as Business"
        menu.addItem(item(kind, #selector(flipKind)))
        menu.addItem(item("Remove…", #selector(removeAccount)))
        guard !model.accounts.isEmpty else { return }
        menu.addItem(.separator())
        for (index, account) in model.accounts.enumerated() {
            let entry = item("\(account.name) (\(account.kind.label))", #selector(selectAccount(_:)),
                             key: index < 9 ? "\(index + 1)" : "")
            entry.representedObject = account.id
            entry.state = model.state.book.selectedID == account.id ? .on : .off
            menu.addItem(entry)
        }
    }

    private func item(_ title: String, _ action: Selector, key: String = "", modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.keyEquivalentModifierMask = modifiers
        entry.target = self
        return entry
    }

    private func add(_ menu: NSMenu, to main: NSMenu) {
        let holder = main.addItem(withTitle: menu.title, action: nil, keyEquivalent: "")
        holder.submenu = menu
    }

    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let model else { return false }
        switch item.action {
        case #selector(toggleHideChats):
            item.title = model.chatsHidden ? "Show Chats" : "Hide Chats"
            return model.selected != nil
        case #selector(textBigger): return (model.selected?.zoom ?? TextSize.steps.last!) < TextSize.steps.last!
        case #selector(textSmaller): return (model.selected?.zoom ?? TextSize.steps.first!) > TextSize.steps.first!
        case #selector(textActualSize): return model.selected.map { $0.zoom != 1 } ?? false
        case #selector(nextUnread), #selector(previousUnread): return model.totalUnread > 0
        case #selector(toggleQuiet): item.state = model.state.quiet ? .on : .off
        case #selector(chooseAppearance(_:)):
            item.state = (item.representedObject as? String) == model.state.appearance.rawValue ? .on : .off
        case #selector(renameAccount), #selector(flipKind), #selector(removeAccount), #selector(reloadAccount):
            return model.selected != nil
        default: break
        }
        return true
    }

    @objc private func toggleHideChats() { model.chatsHidden.toggle() }
    @objc private func nextUnread() { model.showNextUnread(1) }
    @objc private func previousUnread() { model.showNextUnread(-1) }
    @objc private func textBigger() { zoomSelected(TextSize.bigger) }
    @objc private func textSmaller() { zoomSelected(TextSize.smaller) }
    @objc private func textActualSize() { zoomSelected { _ in 1 } }

    private func zoomSelected(_ change: (Double) -> Double) {
        guard let account = model.selected else { return }
        model.setZoom(account.id, change(account.zoom))
    }

    @objc private func showSettings() {
        if settingsWindow == nil { settingsWindow = SettingsWindow.make(model: model) }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    /// Also reached from Settings › Agents through the responder chain.
    @objc func showAgentActivity() {
        if activityWindow == nil { activityWindow = AgentActivityWindow.make(model: model) }
        activityWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func toggleQuiet() { model.setQuiet(!model.state.quiet) }
    @objc private func reloadAccount() { model.reloadSelected() }
    @objc private func showMainWindow() { showWindow() }

    @objc private func chooseAppearance(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let choice = AppearanceChoice(rawValue: raw) else { return }
        model.setAppearance(choice)
    }

    @objc private func addAccount() {
        showWindow()
        model.sheet = .add
    }

    @objc private func renameAccount() {
        guard let id = model.selected?.id else { return }
        showWindow()
        model.sheet = .rename(id)
    }

    @objc private func flipKind() {
        guard let account = model.selected else { return }
        model.setKind(account.id, to: account.kind == .business ? .personal : .business)
    }

    @objc private func removeAccount() {
        guard let account = model.selected else { return }
        showWindow()
        model.removing = account
    }

    @objc private func selectAccount(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        model.select(id)
    }
}
