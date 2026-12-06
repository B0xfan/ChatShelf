import AppKit
import Carbon.HIToolbox
import Combine

/// The shortcut from anywhere. Carbon's hot keys need no Accessibility permission.
@MainActor
final class GlobalShortcut {
    static var pressed: (() -> Void)?
    private var ref: EventHotKeyRef?
    private static var handlerInstalled = false

    /// Replaces the current shortcut. False when another app already holds that combination.
    func set(_ shortcut: KeyShortcut?) -> Bool {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        guard let shortcut else { return true }
        Self.installHandler()
        let id = EventHotKeyID(signature: OSType(0x4353_4846), id: 1) // "CSHF"
        return RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.carbonModifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr
    }

    private static func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            // Carbon calls this on the main thread.
            MainActor.assumeIsolated { GlobalShortcut.pressed?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}

/// The chat bubble in the Mac's menu bar with the total unread count, and a menu of the accounts.
@MainActor
final class MenuBarIcon: NSObject, NSMenuDelegate {
    private let model: ShelfModel
    private let open: (UUID?) -> Void
    private var item: NSStatusItem?
    private var watch: AnyCancellable?

    init(model: ShelfModel, open: @escaping (UUID?) -> Void) {
        self.model = model
        self.open = open
        super.init()
        watch = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.update() }
        update()
    }

    private func update() {
        guard model.state.menuBarIcon else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        if item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.image = NSImage(systemSymbolName: "bubble.left", accessibilityDescription: "Chat Shelf")
            item.button?.imagePosition = .imageLeading
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            self.item = item
        }
        let total = UnreadCount.dockBadge(total: model.totalUnread)
        item?.button?.title = total ?? ""
        item?.button?.setAccessibilityLabel(total.map { "Chat Shelf, \($0) unread" } ?? "Chat Shelf")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for entry in Self.items(model) {
            if entry.action != nil { entry.target = self }
            menu.addItem(entry)
        }
    }

    /// Each account with its count, then Quiet, then Open Chat Shelf.
    static func items(_ model: ShelfModel) -> [NSMenuItem] {
        var items: [NSMenuItem] = model.accounts.map { account in
            let entry = NSMenuItem(title: account.name, action: #selector(openAccount(_:)), keyEquivalent: "")
            entry.representedObject = account.id
            let count = model.unreadCount(account.id)
            if count > 0 { entry.badge = NSMenuItemBadge(count: count) }
            return entry
        }
        if !items.isEmpty { items.append(.separator()) }
        let quiet = NSMenuItem(title: "Quiet", action: #selector(toggleQuiet), keyEquivalent: "d")
        quiet.keyEquivalentModifierMask = [.command, .shift]
        quiet.state = model.state.quiet ? .on : .off
        items.append(quiet)
        items.append(NSMenuItem(title: "Open Chat Shelf", action: #selector(openApp), keyEquivalent: ""))
        return items
    }

    @objc private func openAccount(_ sender: NSMenuItem) { open(sender.representedObject as? UUID) }
    @objc private func openApp() { open(nil) }
    @objc private func toggleQuiet() { model.setQuiet(!model.state.quiet) }
}

enum LaunchKind {
    /// True when macOS opened Chat Shelf as a login item. Read while launching.
    static var atLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventID == kAEOpenApplication
            && event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}
