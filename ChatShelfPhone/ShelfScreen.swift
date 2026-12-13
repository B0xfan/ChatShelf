import SwiftUI
import WebKit

/// The whole app: WhatsApp's page and the account bar, or the first-open screen when there are no accounts.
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
        .background(TranslationRunner(translator: model.translator))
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

/// Laid out like the WhatsApp app: Chat Shelf's buttons and the account's name on top, WhatsApp's chat list below,
/// accounts in a bar at the bottom. An open chat fills the screen, with WhatsApp's page showing a back button.
struct ShelfScreen: View {
    @ObservedObject var model: PhoneModel
    let account: Account
    @State private var titleHeight: CGFloat = 0
    @State private var barHeight: CGFloat = 0

    var body: some View {
        let chatOpen = model.openChats.contains(account.id) && !model.chatsHidden && !model.failedLoads.contains(account.id)
        let signingIn = model.signedOut.contains(account.id)
        // John's 2026-12-09 recording: as a chat opened, the page grew into the room the title and the bar left, so the list rode up,
        // a grey strip showed at the bottom and the message box dropped into place. Signed in, they float over the page instead,
        // which leaves room for them under the list, so the page is never resized. The sign-in page keeps its own room.
        // A page that fell back to computer width has no room left for them, so they sit above and below it.
        let floating = !signingIn && !model.wideLayouts.contains(account.id)
        VStack(spacing: 0) {
            if !floating && !chatOpen { title(signingIn: signingIn) }
            PageHost(webViews: model.accounts.map { model.page(for: $0).webView }, selected: model.page(for: account).webView)
                .overlay {
                    Group {
                        if model.chatsHidden {
                            PageMessage(title: "Chats hidden", button: "Show Chats") { model.chatsHidden = false }
                        } else if model.failedLoads.contains(account.id) {
                            PageMessage(title: "\(account.name) couldn't load WhatsApp",
                                        text: "Check that the iPhone is online, then try again.",
                                        button: "Try Again") { model.pages[account.id]?.load() }
                        }
                    }
                    // Centred between the floating title and bar, so large text never runs under them.
                    .padding(.top, floating && !chatOpen ? titleHeight : 0)
                    .padding(.bottom, floating && !chatOpen ? barHeight : 0)
                }
                // VoiceOver reads the title before WhatsApp's page and the bar after it, as when they sat above and below it.
                .overlay(alignment: .top) {
                    if floating && !chatOpen {
                        title(signingIn: false).background(Color(.systemBackground))
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { titleHeight = $0 }
                            .accessibilitySortPriority(1)
                    }
                }
                .overlay(alignment: .bottom) {
                    if floating && !chatOpen {
                        AccountBar(model: model).frame(maxWidth: .infinity).background(Color(.systemBackground))
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
                    }
                }
        }
        // WhatsApp's page ends above the account bar, so the last chats, its drawers and the sign-in page stay reachable.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !floating && !chatOpen { AccountBar(model: model) }
        }
        // Every account's page, so one switched to is already laid out with the room.
        .task(id: "\(titleHeight) \(barHeight) \(model.accounts.count)") {
            guard titleHeight > 0 else { return }
            for other in model.accounts { model.page(for: other).setCover(top: titleHeight, bottom: barHeight) }
        }
        // An open chat's colour behind the clock and the home bar, not white strips (John's 8:28 screenshot).
        .background((chatOpen ? PhoneTheme.chatBackground : Color(.systemBackground)).ignoresSafeArea())
        // Chat Shelf's title and account bar fade as the chat slides in over the list.
        .animation(.smooth(duration: 0.35), value: chatOpen)
    }

    /// Chat Shelf's buttons and the account's name, above WhatsApp's chat list.
    private func title(signingIn: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                PageMenu(model: model, account: account)
                Spacer()
                QuietButton(model: model)
                Button { model.newChat(account.id) } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(PhoneTheme.tint, in: Circle())
                }
                .disabled(signingIn || model.chatsHidden)
                .accessibilityLabel("New chat")
            }
            .padding(.horizontal, 16)
            Text(account.name)
                .font(.largeTitle.bold())
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            if signingIn && !model.chatsHidden { SignInHelp() }
        }
    }
}

/// A round 44-point button with a light border, as in the approved mockups.
private struct RoundChrome: ViewModifier {
    var filled = false
    var ink = PhoneTheme.tint

    func body(content: Content) -> some View {
        content
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(filled ? Color.white : ink)
            .frame(width: 44, height: 44)
            .background(filled ? PhoneTheme.tint : Color(.systemBackground), in: Circle())
            .overlay(Circle().stroke(PhoneTheme.line, lineWidth: filled ? 0 : 1))
            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
    }
}

/// Quiet: no alerts or sounds from any account. Unread counts still show.
struct QuietButton: View {
    @ObservedObject var model: PhoneModel

    var body: some View {
        let on = model.state.quiet
        Button { model.setQuiet(!on) } label: {
            Image(systemName: on ? "moon.fill" : "moon").modifier(RoundChrome(filled: on))
        }
        .accessibilityLabel("Quiet")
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
                        // Signed in, the page's scale stops at 2, so a bigger step would change nothing on screen.
                        .disabled(account.zoom >= TextSize.steps.last! || AccountPage.phoneScale(account.zoom) >= 2)
                }
                .menuActionDismissBehavior(.disabled)
            }
            Button(model.chatsHidden ? "Show Chats" : "Hide Chats", systemImage: model.chatsHidden ? "eye" : "eye.slash") {
                model.chatsHidden.toggle()
            }
            Button("Settings", systemImage: "gearshape") { model.sheet = .settings }
        } label: {
            Image(systemName: "ellipsis").modifier(RoundChrome(ink: .primary))
        }
        .accessibilityLabel("Chat Shelf menu")
    }
}

/// Accounts in a floating bar at the bottom, where the WhatsApp app has its tabs. Press and hold one for its menu.
// shortcut: every account gets an equal slot, which gets tight past about six accounts; scroll the bar if people add more.
struct AccountBar: View {
    @ObservedObject var model: PhoneModel

    var body: some View {
        HStack(spacing: 4) {
            ForEach(model.accounts) { account in
                AccountTab(model: model, account: account)
            }
            Button { model.sheet = .add } label: {
                VStack(spacing: 3) {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(PhoneTheme.tint)
                        .frame(height: 30)
                    Text("Add").font(.system(size: 11, weight: .medium))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add account")
        }
        .padding(.horizontal, 5)
        .frame(height: 66)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(PhoneTheme.line))
        .shadow(color: .black.opacity(0.14), radius: 12, y: 8)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }
}

struct AccountTab: View {
    @ObservedObject var model: PhoneModel
    let account: Account

    var body: some View {
        let selected = model.state.book.selectedID == account.id
        let count = model.unreadCount(account.id)
        Button { model.select(account.id) } label: {
            VStack(spacing: 3) {
                Text(PhoneTheme.initials(account.name))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(PhoneTheme.color(for: account), in: RoundedRectangle(cornerRadius: 9))
                    .overlay(alignment: .topTrailing) {
                        if let text = UnreadCount.badgeText(count) {
                            Text(text)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 22, minHeight: 22)
                                .background(account.muted ? PhoneTheme.badgeMuted : PhoneTheme.badge, in: Capsule())
                                .overlay(Capsule().stroke(Color(.systemBackground), lineWidth: 2))
                                .fixedSize()
                                .offset(x: 12, y: -7)
                        }
                    }
                HStack(spacing: 2) {
                    if account.muted { Image(systemName: "bell.slash.fill").font(.system(size: 9)) }
                    Text(account.name).font(.system(size: 11, weight: selected ? .bold : .medium)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(selected ? Color(.systemGray5) : Color.clear, in: Capsule())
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
