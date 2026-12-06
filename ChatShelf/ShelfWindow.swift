import AppKit
import SwiftUI

/// The Chat Shelf window. Off-screen copies are used for screenshots, so it can sit anywhere.
final class ShelfWindow: NSWindow {
    static let titleItem = NSToolbarItem.Identifier("ChatShelfTitle")
    static let quietItem = NSToolbarItem.Identifier("ChatShelfQuiet")
    static let addItem = NSToolbarItem.Identifier("ChatShelfAdd")
    static let items: [NSToolbarItem.Identifier] = [addItem, titleItem, .flexibleSpace, quietItem]

    var allowsOffscreen = false

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        allowsOffscreen ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }

    @MainActor
    static func make(model: ShelfModel, toolbarDelegate: NSToolbarDelegate, frame: NSRect = NSRect(x: 0, y: 0, width: 1200, height: 760)) -> ShelfWindow {
        let window = ShelfWindow(contentRect: frame,
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                 backing: .buffered, defer: false)
        window.title = "Chat Shelf"
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 760, height: 520)
        let toolbar = NSToolbar(identifier: "ChatShelfToolbar")
        toolbar.delegate = toolbarDelegate
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.contentView = NSHostingView(rootView: ShelfView(model: model))
        window.setContentSize(frame.size)
        window.center()
        return window
    }

    @MainActor
    static func toolbarItem(_ id: NSToolbarItem.Identifier, model: ShelfModel) -> NSToolbarItem? {
        switch id {
        case titleItem:
            let item = NSToolbarItem(itemIdentifier: id)
            let host = NSHostingView(rootView: WindowTitle(model: model))
            host.frame.size = NSSize(width: 320, height: 32)
            item.view = host
            item.label = "Account"
            if #available(macOS 15.0, *) { item.isBordered = false }
            return item
        case addItem:
            let item = NSToolbarItem(itemIdentifier: id)
            item.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "Add account")
            item.label = "Add Account"
            item.toolTip = "Add a WhatsApp account (⌘N)"
            item.isBordered = true
            item.action = Selector(("addAccount")) // the app delegate's Add Account…, through the responder chain
            return item
        case quietItem:
            let item = NSToolbarItem(itemIdentifier: id)
            let host = NSHostingView(rootView: QuietButton(model: model).padding(.trailing, 8))
            host.frame.size = host.fittingSize
            item.view = host
            item.label = "Quiet"
            item.toolTip = "Hold back all notifications"
            // New macOS puts every toolbar item on its own glass capsule. Our button is already a pill, so drop the capsule.
            if #available(macOS 15.0, *) { item.isBordered = false }
            return item
        default:
            return nil
        }
    }
}

/// Toolbar for windows the app makes itself (screenshots), with no menu actions behind it.
@MainActor
final class PlainToolbarDelegate: NSObject, NSToolbarDelegate {
    let model: ShelfModel
    init(model: ShelfModel) { self.model = model }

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
}
