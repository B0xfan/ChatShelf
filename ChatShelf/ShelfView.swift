import CoreImage
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// The main window: the account sidebar and the chosen account's WhatsApp page.
struct ShelfView: View {
    @ObservedObject var model: ShelfModel

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(model: model)
                .frame(width: Theme.sidebarWidth)
            Rectangle().fill(Theme.line).frame(width: 1)
            MainArea(model: model)
        }
        .frame(minWidth: 760, minHeight: 480)
        .tint(Theme.personal)
        .background(TranslationRunner(translator: model.translator))
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .add:
                AddAccountSheet(model: model)
            case .rename(let id):
                if let account = model.state.book.account(id) {
                    RenameSheet(model: model, account: account)
                }
            }
        }
        .alert(removeTitle, isPresented: removingBinding, presenting: model.removing) { account in
            Button("Remove", role: .destructive) {
                Task { await model.remove(account.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { account in
            Text("This signs \(account.name) out of WhatsApp on this Mac and deletes its saved login. Your other accounts aren't affected.")
        }
    }

    private var removeTitle: String { "Remove \(model.removing?.name ?? "this account")?" }

    private var removingBinding: Binding<Bool> {
        Binding(get: { model.removing != nil }, set: { if !$0 { model.removing = nil } })
    }
}

// MARK: Sidebar

struct SidebarView: View {
    @ObservedObject var model: ShelfModel
    @State private var dragging: UUID?
    @State private var dropTarget: UUID?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical) {
                VStack(spacing: 8) {
                    ForEach(model.accounts) { account in
                        Button { model.select(account.id) } label: {
                            AccountTile(account: account, unread: model.unreadCount(account.id),
                                        selected: !model.showingDrafts && !model.showingAdmin && model.state.book.selectedID == account.id,
                                        signedOut: model.signedOut.contains(account.id))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(account.name)
                        .contextMenu { AccountMenu(model: model, account: account) }
                        .overlay(alignment: lineEdge(account.id)) {
                            if dropTarget == account.id {
                                Capsule().fill(Theme.personal).frame(width: 80, height: 3).offset(y: lineEdge(account.id) == .top ? -5.5 : 5.5)
                            }
                        }
                        .onDrag {
                            dragging = account.id
                            // A private type, so a tile dropped on the WhatsApp page can't type anything into a chat.
                            let item = NSItemProvider()
                            item.registerDataRepresentation(forTypeIdentifier: UTType.chatShelfAccount.identifier, visibility: .ownProcess) { done in
                                done(Data(account.id.uuidString.utf8), nil)
                                return nil
                            }
                            return item
                        }
                        .onDrop(of: [.chatShelfAccount], delegate: TileDrop(target: account.id, dragging: $dragging, dropTarget: $dropTarget, model: model))
                    }
                    if !model.accounts.isEmpty {
                        Rectangle().fill(Theme.line).frame(width: 40, height: 1).padding(.vertical, 4)
                        Button { model.showDrafts() } label: {
                            DraftsTile(count: model.drafts.count, selected: model.showingDrafts).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Replies drafted for you, waiting for you to send")
                        Button { model.showAdmin() } label: {
                            DraftsTile(count: model.adminWaiting, selected: model.showingAdmin, title: "Admin", symbol: "checkmark.shield")
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Playa Pages admin: claims, photos and reports waiting for you")
                    }
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Theme.sidebar)
    }
}

struct AccountTile: View {
    let account: Account
    let unread: Int
    let selected: Bool
    var signedOut = false

    var body: some View {
        VStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 12)
                .fill(Theme.color(for: account))
                .frame(width: 40, height: 40)
                .overlay(Text(account.kind.badgeLetter)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white))
                .opacity(signedOut ? 0.55 : 1)
                .overlay(alignment: .topTrailing) {
                    if let text = signedOut ? "!" : UnreadCount.badgeText(unread) {
                        Text(text)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(signedOut ? Theme.warning : account.muted ? Theme.badgeMuted : Theme.badge))
                            .overlay(Capsule().strokeBorder(selected ? Theme.tileSelected : Theme.sidebar, lineWidth: 2).padding(-2))
                            .fixedSize()
                            .offset(x: 6, y: -5)
                    }
                }
                .padding(.bottom, 1)
            HStack(spacing: 3) {
                if account.muted {
                    Image(systemName: "bell.slash")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                Text(account.name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(selected ? Theme.primaryText : Theme.tileText)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: 88)
            Text(signedOut ? "Signed out" : account.kind.label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(signedOut ? Theme.warningText : Theme.kindText(account.kind))
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(signedOut ? Theme.warning.opacity(0.18) : Theme.kindFill(account.kind)))
        }
        .padding(.top, 8)
        .padding(.bottom, 7)
        .padding(.horizontal, 6)
        .frame(width: Theme.tileWidth)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Theme.tileSelected)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.tileBorder))
                    .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var accessibilityText: String {
        var parts = [account.name, signedOut ? "Signed out" : account.kind.label]
        if unread > 0 { parts.append("\(unread) unread") }
        if account.muted { parts.append("muted") }
        return parts.joined(separator: ", ")
    }
}

struct AccountMenu: View {
    @ObservedObject var model: ShelfModel
    let account: Account

    var body: some View {
        Button("Rename…") { model.sheet = .rename(account.id) }
        if account.kind == .personal {
            Button("Mark as Business") { model.setKind(account.id, to: .business) }
        } else {
            Button("Mark as Personal") { model.setKind(account.id, to: .personal) }
        }
        Divider()
        Button(account.muted ? "Unmute Notifications" : "Mute Notifications") { model.setMuted(account.id, !account.muted) }
        Picker("Color", selection: Binding(get: { account.color }, set: { model.setColor(account.id, $0) })) {
            ForEach(AccountColor.allCases, id: \.self) { color in
                Label { Text(color.label) } icon: { Image(nsImage: Theme.swatch(color)) }
                    .tag(AccountColor?.some(color))
            }
            Divider()
            Text("Default").tag(AccountColor?.none)
        }
        Divider()
        Button("Move Up") { model.move(account.id, by: -1) }
            .disabled(model.state.book.neighbor(of: account.id, -1) == nil)
        Button("Move Down") { model.move(account.id, by: 1) }
            .disabled(model.state.book.neighbor(of: account.id, 1) == nil)
        Divider()
        Button("Reload Account") { model.pages[account.id]?.reload() }
            .keyboardShortcut("r")
        Button("Remove…") { model.removing = account }
    }
}

extension UTType {
    // A dynamic type: an exported one would need its own Info.plist entry, and this one never leaves the app.
    static let chatShelfAccount = UTType(filenameExtension: "chatshelf-account", conformingTo: .data) ?? .data
}

private extension SidebarView {
    /// The green line goes on the side the dragged tile will land: above when moving up, below when moving down.
    func lineEdge(_ target: UUID) -> Alignment {
        let index = { (id: UUID?) in model.accounts.firstIndex { $0.id == id } ?? 0 }
        return index(dragging) > index(target) ? .top : .bottom
    }
}

/// Dropping a dragged tile on another puts it in that tile's place.
struct TileDrop: DropDelegate {
    let target: UUID
    @Binding var dragging: UUID?
    @Binding var dropTarget: UUID?
    let model: ShelfModel

    func validateDrop(info: DropInfo) -> Bool { dragging != nil }

    func dropEntered(info: DropInfo) {
        dropTarget = dragging == target ? nil : target
    }

    func dropExited(info: DropInfo) {
        if dropTarget == target { dropTarget = nil }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        defer { dragging = nil; dropTarget = nil }
        guard let dragging else { return false }
        MainActor.assumeIsolated { model.move(dragging, to: target) }
        return true
    }
}

// MARK: Main area

struct MainArea: View {
    @ObservedObject var model: ShelfModel

    var body: some View {
        Group {
            if let account = model.selected {
                // The pages stay in the window under the Drafts page: WebKit freezes a page taken out of its window.
                // The Admin page too, so its waiting count keeps updating while it isn't shown.
                let shown = model.showingAdmin ? model.admin.webView : model.page(for: account).webView
                WebViewHost(webViews: model.accounts.map { model.page(for: $0).webView } + [model.admin.webView],
                                selected: shown,
                                takesDrops: !model.chatsHidden && !model.showingDrafts)
                        .overlay {
                            if model.chatsHidden {
                                HiddenChatsCover(model: model, webView: shown)
                                    .id(model.showingAdmin ? "admin" : account.id.uuidString)
                            } else if model.showingDrafts {
                                DraftsPage(model: model, webView: model.page(for: account).webView)
                            } else if model.showingAdmin, model.adminFailed {
                                ShelfMessage(title: "The admin page couldn't load",
                                             text: "Check that the Mac is online, then try again.",
                                             button: "Try Again") { model.admin.load() }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(Theme.main)
                            } else if !model.showingAdmin, model.failedLoads.contains(account.id) {
                                ShelfMessage(title: "\(account.name) couldn't load WhatsApp",
                                             text: "Check that the Mac is online, then try again.",
                                             button: "Try Again") { model.pages[account.id]?.load() }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(Theme.main)
                            }
                        }
            } else {
                ShelfMessage(title: "Add your first WhatsApp account",
                             text: "Each account keeps its own login, so personal and business chats stay apart.",
                             button: "Add Account") { model.sheet = .add }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.main)
    }
}

/// The window title: the chosen account's name, with its type and unread count under it.
struct WindowTitle: View {
    @ObservedObject var model: ShelfModel

    var body: some View {
        HStack(spacing: 10) {
            text
            if model.showingAdmin {
                Button { model.admin.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }
                    .controlSize(.small)
                    .help("Load the admin page again (⌘R)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 8)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.showingDrafts ? "Drafts" : model.showingAdmin ? "Admin" : model.selected?.name ?? "Chat Shelf")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            if model.showingAdmin {
                Text(model.adminHost)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryText)
            } else if model.showingDrafts {
                Text(model.drafts.isEmpty ? "Nothing waiting" : "\(model.drafts.count) waiting for you")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryText)
            } else if let account = model.selected, model.signedOut.contains(account.id) {
                Text("Signed out · scan the code with your phone to link it again")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.warningText)
            } else if let account = model.selected {
                Text(model.subtitle(for: account))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// View › Hide Chats: a blurred picture of the page covers it, so nothing readable shows and nothing
/// new appears until Show Chats. Opaque underneath, so the live page never shows through.
struct HiddenChatsCover: View {
    @ObservedObject var model: ShelfModel
    let webView: WKWebView
    @State private var blurred: NSImage?

    var body: some View {
        ZStack {
            Theme.main
            if let blurred {
                Image(nsImage: blurred).resizable()
                Theme.main.opacity(0.3)
            }
            VStack(spacing: 10) {
                Text("Chats hidden")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                Button("Show Chats") { model.chatsHidden = false }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                Text("or press ⇧⌘B")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .contentShape(Rectangle())
        .task {
            // Typing must not reach the hidden page.
            if let window = webView.window, (window.firstResponder as? NSView)?.isDescendant(of: webView) == true {
                window.makeFirstResponder(nil)
            }
            if let image = try? await webView.takeSnapshot(configuration: nil) { blurred = Self.blur(image) }
        }
    }

    static func blur(_ image: NSImage) -> NSImage? {
        guard let tiff = image.tiffRepresentation, let input = CIImage(data: tiff) else { return nil }
        let output = input.clampedToExtent().applyingGaussianBlur(sigma: 18).cropped(to: input.extent)
        guard let cgImage = CIContext().createCGImage(output, from: input.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: image.size)
    }
}

/// A centered message with one button: the empty shelf, or a page that failed to load.
struct ShelfMessage: View {
    let title: String
    let text: String
    let button: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ChatArt()
                .padding(.bottom, 10)
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .padding(.bottom, 8)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
                .padding(.bottom, 16)
            Button(button, action: action)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            Spacer()
        }
        .padding(.top, 88)
    }
}

struct ChatArt: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(Theme.placeholderArt)
            .frame(width: 56, height: 56)
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Theme.personal)
                    .frame(width: 26, height: 18)
                    .overlay(HStack(spacing: 3.4) {
                        ForEach(0..<3, id: \.self) { _ in Circle().fill(.white).frame(width: 3.2, height: 3.2) }
                    })
            }
            .accessibilityHidden(true)
    }
}

/// Shows the chosen account's web view. Every account's page stays in the window, hidden when not chosen:
/// WebKit freezes a page taken out of its window, and WhatsApp then loads all over again when shown.
struct WebViewHost: NSViewRepresentable {
    let webViews: [WKWebView]
    let selected: WKWebView
    /// False under the Drafts page or the hidden-chats cover, so a file dropped there doesn't land in the chat below.
    let takesDrops: Bool
    /// WebKit's own drop types, read off a page before any is changed.
    @MainActor private static var dropTypes: [NSPasteboard.PasteboardType] = []

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        updateNSView(container, context: context)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        for webView in webViews where webView.superview !== container {
            webView.removeFromSuperview()
            webView.frame = container.bounds
            webView.autoresizingMask = [.width, .height]
            container.addSubview(webView)
        }
        // Show the chosen page first, so typing focus can move to it when the old page hides.
        // Only the shown page takes drops: a hidden page still caught them, so files dragged into
        // Rissa's chat landed in the Playa Pages account's open chat (John 2026-12-12).
        if Self.dropTypes.isEmpty { Self.dropTypes = webViews.first { !$0.registeredDraggedTypes.isEmpty }?.registeredDraggedTypes ?? [] }
        selected.isHidden = false
        if takesDrops { selected.registerForDraggedTypes(Self.dropTypes) } else { selected.unregisterDraggedTypes() }
        for webView in webViews where webView !== selected {
            webView.isHidden = true
            webView.unregisterDraggedTypes()
        }
    }
}
