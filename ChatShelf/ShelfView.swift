import SwiftUI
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

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical) {
                VStack(spacing: 8) {
                    ForEach(model.accounts) { account in
                        Button { model.select(account.id) } label: {
                            AccountTile(account: account, unread: model.unreadCount(account.id),
                                        selected: model.state.book.selectedID == account.id)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(account.name)
                        .contextMenu { AccountMenu(model: model, account: account) }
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

    var body: some View {
        VStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 12)
                .fill(Theme.color(for: account.kind))
                .frame(width: 40, height: 40)
                .overlay(Text(account.kind.badgeLetter)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white))
                .overlay(alignment: .topTrailing) {
                    if let text = UnreadCount.badgeText(unread) {
                        Text(text)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(Theme.badge))
                            .overlay(Capsule().strokeBorder(selected ? Theme.tileSelected : Theme.sidebar, lineWidth: 2).padding(-2))
                            .fixedSize()
                            .offset(x: 6, y: -5)
                    }
                }
                .padding(.bottom, 1)
            Text(account.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(selected ? Theme.primaryText : Theme.tileText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: 88)
            Text(account.kind.label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.kindText(account.kind))
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(Theme.kindFill(account.kind)))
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
        var parts = [account.name, account.kind.label]
        if unread > 0 { parts.append("\(unread) unread") }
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
        Button("Reload Account") { model.pages[account.id]?.reload() }
        Divider()
        Button("Remove…") { model.removing = account }
    }
}

// MARK: Main area

struct MainArea: View {
    @ObservedObject var model: ShelfModel

    var body: some View {
        Group {
            if let account = model.selected {
                WebViewHost(webViews: model.accounts.map { model.page(for: $0).webView },
                                selected: model.page(for: account).webView)
                        .overlay {
                            if model.failedLoads.contains(account.id) {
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
        VStack(alignment: .leading, spacing: 0) {
            Text(model.selected?.name ?? "Chat Shelf")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            if let account = model.selected {
                Text(([account.kind.label] + [UnreadCount.headerText(model.unreadCount(account.id))].compactMap { $0 })
                        .joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 8)
        .accessibilityElement(children: .combine)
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
        selected.isHidden = false
        for webView in webViews where webView !== selected { webView.isHidden = true }
    }
}
