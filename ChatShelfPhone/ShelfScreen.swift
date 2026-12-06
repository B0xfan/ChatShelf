import SwiftUI
import WebKit

/// The whole app: the accounts row and WhatsApp's page, or the first-open screen when there are no accounts.
struct PhoneRoot: View {
    @ObservedObject var model: PhoneModel
    @State private var newName = ""

    var body: some View {
        Group {
            if let account = model.selected {
                ShelfScreen(model: model, account: account)
            } else {
                EmptyShelf { model.sheet = .add }
            }
        }
        .tint(PhoneTheme.tint)
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .add: AddAccountSheet(model: model)
            case .settings: SettingsSheet(model: model)
            }
        }
        .alert("Rename", isPresented: present($model.renaming), presenting: model.renaming) { account in
            TextField("Name", text: $newName)
            Button("Rename") { try? model.rename(account.id, to: newName) }
                .disabled((try? AccountBook.clean(newName)) == nil)
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Only you see this name.") }
        .alert("Remove \(model.removing?.name ?? "this account")?", isPresented: present($model.removing), presenting: model.removing) { account in
            Button("Remove", role: .destructive) { Task { await model.remove(account.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { account in
            Text("This signs \(account.name) out of WhatsApp on this iPhone and deletes its saved login. Your other accounts aren't affected.")
        }
        .onChange(of: model.renaming) { _, account in newName = account?.name ?? "" }
        .preferredColorScheme(PhoneTheme.scheme(model.state.appearance))
    }

    private func present(_ item: Binding<Account?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }
}

struct ShelfScreen: View {
    @ObservedObject var model: PhoneModel
    let account: Account

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(account.name).font(.headline).lineLimit(1).padding(.horizontal, 110)
                HStack {
                    QuietPill(model: model)
                    Spacer()
                    PageMenu(model: model, account: account)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            AccountRow(model: model)
            if model.signedOut.contains(account.id) && !model.chatsHidden { SignInHelp() }
            Rectangle().fill(PhoneTheme.line).frame(height: 1)

            PageHost(webViews: model.accounts.map { model.page(for: $0).webView }, selected: model.page(for: account).webView)
                .overlay {
                    if model.chatsHidden {
                        PageMessage(title: "Chats hidden", button: "Show Chats") { model.chatsHidden = false }
                    } else if model.failedLoads.contains(account.id) {
                        PageMessage(title: "\(account.name) couldn't load WhatsApp",
                                    text: "Check that the iPhone is online, then try again.",
                                    button: "Try Again") { model.pages[account.id]?.load() }
                    }
                }
                .ignoresSafeArea(.container, edges: .bottom)
        }
    }
}

/// Quiet: no alerts or sounds from any account. Unread counts still show.
struct QuietPill: View {
    @ObservedObject var model: PhoneModel

    var body: some View {
        let on = model.state.quiet
        Button { model.setQuiet(!on) } label: {
            Label("Quiet", systemImage: on ? "moon.fill" : "moon")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(height: 34)
                .foregroundStyle(on ? Color.white : PhoneTheme.tint)
                .background(on ? PhoneTheme.tint : PhoneTheme.chip, in: Capsule())
        }
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(on ? "Alerts are off for every account" : "Turns off alerts for every account")
    }
}

/// The ••• menu: Reload, this account's text size, Hide Chats and Settings.
struct PageMenu: View {
    @ObservedObject var model: PhoneModel
    let account: Account

    var body: some View {
        Menu {
            Button("Reload", systemImage: "arrow.clockwise") { model.reload(account.id) }
            Section("Text size for \(account.name)") {
                // The menu stays open between taps, so each tap reads the zoom as it is now.
                ControlGroup {
                    Button("Smaller", systemImage: "textformat.size.smaller") { model.setZoom(account.id, TextSize.smaller(model.zoom(account.id))) }
                        .disabled(account.zoom <= TextSize.steps.first!)
                    Button("\(Int((account.zoom * 100).rounded()))%") { model.setZoom(account.id, 1) }
                        .accessibilityLabel("Actual size")
                    Button("Bigger", systemImage: "textformat.size.larger") { model.setZoom(account.id, TextSize.bigger(model.zoom(account.id))) }
                        .disabled(account.zoom >= TextSize.steps.last!)
                }
                .menuActionDismissBehavior(.disabled)
            }
            Button(model.chatsHidden ? "Show Chats" : "Hide Chats", systemImage: model.chatsHidden ? "eye" : "eye.slash") {
                model.chatsHidden.toggle()
            }
            Button("Settings", systemImage: "gearshape") { model.sheet = .settings }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 24))
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel("Page menu")
    }
}

/// Accounts as a row of chips, the iPhone's version of the Mac's sidebar. Press and hold one for its menu.
struct AccountRow: View {
    @ObservedObject var model: PhoneModel

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.accounts) { account in
                        AccountChip(model: model, account: account).id(account.id)
                    }
                    Button { model.sheet = .add } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 40, height: 40)
                            .background(PhoneTheme.chip, in: Circle())
                    }
                    .accessibilityLabel("Add account")
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }
            .onChange(of: model.state.book.selectedID) { _, id in withAnimation { scroller.scrollTo(id) } }
        }
    }
}

struct AccountChip: View {
    @ObservedObject var model: PhoneModel
    let account: Account

    var body: some View {
        let selected = model.state.book.selectedID == account.id
        let color = PhoneTheme.color(for: account)
        let count = model.unreadCount(account.id)
        Button { model.select(account.id) } label: {
            HStack(spacing: 8) {
                Text(PhoneTheme.initials(account.name))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(selected ? Color.white.opacity(0.22) : color, in: RoundedRectangle(cornerRadius: 8))
                Text(account.name)
                    .font(.system(size: 15, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                if let text = UnreadCount.badgeText(count) {
                    Text(text)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 22, minHeight: 22)
                        .background(account.muted ? PhoneTheme.badgeMuted : PhoneTheme.badge, in: Capsule())
                }
                if account.muted {
                    Image(systemName: "bell.slash.fill").font(.system(size: 12)).opacity(0.7)
                }
            }
            .padding(.leading, 6)
            .padding(.trailing, count > 0 ? 10 : 14)
            .frame(height: 40)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? color : PhoneTheme.chip, in: Capsule())
            .contentShape(.contextMenuPreview, Capsule())
        }
        .buttonStyle(.plain)
        .contextMenu { AccountMenu(model: model, account: account) }
        .accessibilityLabel(account.name)
        .accessibilityValue([account.kind.label, UnreadCount.headerText(count), account.muted ? "muted" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Press and hold an account: everything the Mac's right-click menu does.
struct AccountMenu: View {
    @ObservedObject var model: PhoneModel
    let account: Account

    var body: some View {
        let other: AccountKind = account.kind == .personal ? .business : .personal
        Section {
            Button("Rename…", systemImage: "pencil") { model.renaming = account }
            Button("Mark as \(other.label)", systemImage: other == .business ? "briefcase" : "person") { model.setKind(account.id, to: other) }
        }
        Section {
            Toggle(isOn: Binding(get: { account.muted }, set: { model.setMuted(account.id, $0) })) {
                Label("Mute Notifications", systemImage: "bell.slash")
            }
            Picker("Color", selection: Binding(get: { account.tileColor }, set: { color in
                // The kind's own color is kept as "none", as on the Mac.
                var plain = account
                plain.color = nil
                model.setColor(account.id, color == plain.tileColor ? nil : color)
            })) {
                ForEach(AccountColor.allCases, id: \.self) { color in
                    Label(color.label, systemImage: "circle.fill").tint(PhoneTheme.color(color)).tag(color)
                }
            }
            .pickerStyle(.palette)
        }
        Section {
            Button("Move Left", systemImage: "arrow.left") { model.move(account.id, by: -1) }
                .disabled(model.accounts.first?.id == account.id)
            Button("Move Right", systemImage: "arrow.right") { model.move(account.id, by: 1) }
                .disabled(model.accounts.last?.id == account.id)
            Button("Reload Account", systemImage: "arrow.clockwise") { model.reload(account.id) }
        }
        Button("Remove…", systemImage: "trash", role: .destructive) { model.removing = account }
    }
}

/// You can't scan a code shown on the same phone, so WhatsApp's typed code is the way in.
struct SignInHelp: View {
    private let steps = [
        "Below, tap \u{201C}Log in with phone number\u{201D} and enter the number of this account.",
        "WhatsApp shows an 8-letter code.",
        "In WhatsApp on the phone that has this account, go to Linked devices, Link a device, then Link with phone number, and type the code.",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sign in without scanning")
                .font(.headline)
                .foregroundStyle(PhoneTheme.cardTitle)
            ForEach(steps.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(index + 1)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Color(hex: 0x1F8A5B), in: Circle())
                        .accessibilityHidden(true)
                    Text(steps[index]).font(.subheadline)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PhoneTheme.card, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }
}

/// Covers the page with a message and one button. Opaque, so nothing from the page shows through.
struct PageMessage: View {
    let title: String
    var text: String?
    let button: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(title).font(.headline).multilineTextAlignment(.center)
            if let text { Text(text).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            Button(button, action: action).buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .contentShape(Rectangle())
    }
}

/// Holds every account's page, so the hidden ones keep their unread counts up to date; only the chosen one shows.
struct PageHost: UIViewRepresentable {
    let webViews: [WKWebView]
    let selected: WKWebView

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ view: UIView, context: Context) {
        for webView in webViews where webView.superview !== view {
            webView.frame = view.bounds
            webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(webView)
        }
        for webView in webViews { webView.isHidden = webView !== selected }
    }
}

/// First open: no accounts yet.
struct EmptyShelf: View {
    let add: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("Chat Shelf").font(.headline).padding(.top, 12)
            Spacer()
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 28).fill(PhoneTheme.card).frame(width: 150, height: 120)
                RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0x1F8A5B)).frame(width: 58, height: 58)
                    .rotationEffect(.degrees(-8)).offset(x: 24, y: 30)
                RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0x0F6B63)).frame(width: 58, height: 58)
                    .rotationEffect(.degrees(7)).offset(x: 66, y: 26)
                Text("2").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 24, height: 24).background(PhoneTheme.badge, in: Circle()).offset(x: 108, y: 18)
            }
            .frame(width: 150, height: 120)
            .padding(.bottom, 12)
            .accessibilityHidden(true)
            Text("Add your first WhatsApp account").font(.title2.bold()).multilineTextAlignment(.center)
            Text("Keep Personal and Business chats side by side, each with its own login.")
                .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button(action: add) {
                Text("Add Account").font(.headline).frame(maxWidth: .infinity).frame(height: 50)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 14))
            .padding(.top, 12)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
    }
}
