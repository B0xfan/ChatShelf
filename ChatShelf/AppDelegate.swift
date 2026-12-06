import AppKit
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
            other.activate()
            exit(0)
        }
        model = ShelfModel(mode: .real, file: .standard(), notifier: Notifier(live: true))
        NSApp.mainMenu = makeMainMenu()
        window = ShelfWindow.make(model: model, toolbarDelegate: self)
        window.delegate = self
        window.setFrameAutosaveName("ChatShelfMain")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in await model.start() }
        let model = model!
        AgentSocket.listen { request in await AgentRouter.handle(request, model: model) }

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.didWake() }
        }
        NotificationCenter.default.addObserver(forName: .chatShelfShowWindow, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.showWindow() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWindow() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func showWindow() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: Toolbar: title in the middle, Quiet on the right, as in the mockup

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, ShelfWindow.titleItem, .flexibleSpace, ShelfWindow.quietItem]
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
        app.addItem(item("Notifications", #selector(toggleNotifications)))
        app.addItem(item("Notification Sound", #selector(toggleSound)))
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
        view.addItem(item("Reload Account", #selector(reloadAccount), key: "r"))
        view.addItem(.separator())
        let fullScreen = view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        add(view, to: main)

        accountMenu.delegate = self
        add(accountMenu, to: main)

        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(item("Chat Shelf", #selector(showMainWindow), key: "0"))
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
        case #selector(toggleNotifications): item.state = model.state.notificationsOn ? .on : .off
        case #selector(toggleSound):
            item.state = model.state.soundOn ? .on : .off
            return model.state.notificationsOn
        case #selector(toggleQuiet): item.state = model.state.quiet ? .on : .off
        case #selector(chooseAppearance(_:)):
            item.state = (item.representedObject as? String) == model.state.appearance.rawValue ? .on : .off
        case #selector(renameAccount), #selector(flipKind), #selector(removeAccount), #selector(reloadAccount):
            return model.selected != nil
        default: break
        }
        return true
    }

    @objc private func toggleNotifications() { model.setNotifications(!model.state.notificationsOn) }
    @objc private func toggleSound() { model.setSound(!model.state.soundOn) }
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
