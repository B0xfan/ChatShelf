import AppKit
import Combine
import ServiceManagement
import WebKit

enum ShelfSheet: Identifiable, Equatable {
    case add
    case rename(UUID)

    var id: String {
        switch self {
        case .add: return "add"
        case .rename(let id): return "rename-\(id.uuidString)"
        }
    }
}

/// The app's state: accounts, their pages, unread counts and the Quiet switch.
@MainActor
final class ShelfModel: ObservableObject {
    @Published private(set) var state: ShelfState
    @Published private(set) var unread: [UUID: Int] = [:]
    @Published var sheet: ShelfSheet?
    @Published var removing: Account?
    /// Accounts whose page last failed to load (no internet, for example). The window offers Try Again.
    @Published private(set) var failedLoads: Set<UUID> = []
    /// Accounts whose page shows WhatsApp's "link a device" code. Cleared once the chat list shows again.
    @Published private(set) var signedOut: Set<UUID> = []
    /// View › Hide Chats: the page is covered by a blur. Stays on when switching accounts; not saved.
    @Published var chatsHidden = false
    /// The shortcut from anywhere couldn't be set: another app holds that combination.
    @Published var shortcutTaken = false
    /// Window › Agent Activity, newest first, last 7 days. Saved next to the account list.
    @Published private(set) var activity: [ActivityEntry]
    /// Replies agents drafted, waiting on the Drafts page, newest first. Saved next to the account list.
    /// Changed only through DraftsModel.swift.
    @Published var drafts: [Draft]
    /// The Drafts page shows in place of the WhatsApp page. Choosing an account leaves it.
    @Published var showingDrafts = false
    /// The Admin page (playapages.com/admin) shows in place of the WhatsApp page. Choosing an account or Drafts leaves it.
    @Published var showingAdmin = false {
        // Left on a listing page, the Admin pane goes back to /admin, so its badge keeps counting.
        didSet { if oldValue, !showingAdmin { adminPage?.backToAdmin() } }
    }
    /// What waits on the Admin page, from its title "(n) Admin", for the sidebar badge.
    @Published private(set) var adminWaiting = 0
    /// The host of the page the Admin pane really shows, for the window's subtitle.
    @Published private(set) var adminHost = ""
    /// The Admin page's last load failed (offline); the pane offers Try Again.
    @Published private(set) var adminFailed = false
    /// Drafts being sent now, and why a draft's last Send or Open Chat didn't work.
    @Published var draftsSending: Set<UUID> = []
    @Published var draftProblems: [UUID: String] = [:]
    /// The draft John is editing; an agent can't replace it meanwhile.
    @Published var editingDraft: UUID?

    let mode: RunMode
    let file: ShelfFile
    let notifier: Notifier
    /// Translate buttons under other people's messages in another language, translated on the Mac.
    let translator = Translator()
    private(set) var pages: [UUID: AccountPage] = [:]
    private var adminPage: AdminPage?
    /// Set by the app: chatshelf:// links clicked on the Admin page go through the same handling as links from outside.
    var openLinks: (([URL]) -> Void)?
    /// Alerts the Quiet switch or the Notifications setting held back (for the self-test).
    private(set) var heldBack = 0
    /// Pages that weren't on screen when the Mac woke; they reload when next shown.
    private(set) var staleAfterWake: Set<UUID> = []
    /// Test runs only: the unread count each fake page starts with.
    var fakeUnread: [UUID: Int] = [:]
    var updatesDock = true
    /// Screenshots only: what the Add sheet starts with.
    var addPreset: (kind: AccountKind, name: String)?

    init(mode: RunMode, file: ShelfFile, notifier: Notifier) {
        self.mode = mode
        self.file = file
        self.notifier = notifier
        state = file.load()
        activity = file.loadActivity()
        drafts = file.loadDrafts()
        notifier.onOpen = { [weak self] id in self?.openFromNotification(id) }
        notifier.onOpenDrafts = { [weak self] in
            self?.showDrafts()
            NotificationCenter.default.post(name: .chatShelfShowWindow, object: nil)
        }
        notifier.onReply = { [weak self] id, chat, text in Task { await self?.replyFromNotification(text, chat: chat, in: id) } }
    }

    var accounts: [Account] { state.book.accounts }
    var selected: Account? { state.book.selected }
    var totalUnread: Int { UnreadCount.total(unread, in: state.book) }

    func unreadCount(_ id: UUID) -> Int { unread[id] ?? 0 }

    /// Creates every account's page so unread badges keep updating in the background.
    func start() async {
        await removeLeftoverStores()
        for account in accounts { _ = page(for: account) }
        _ = admin   // loaded at launch, so its badge counts before it is first shown
        applyAppearance()
        updateDock()
    }

    @discardableResult
    func page(for account: Account) -> AccountPage {
        if let page = pages[account.id] { return page }
        let page = AccountPage(account: account, mode: mode, model: self, fakeUnread: fakeUnread[account.id] ?? 0)
        pages[account.id] = page
        translator.attach(page.webView)
        page.load()
        return page
    }

    /// The Admin page, made the first time it is needed.
    var admin: AdminPage {
        if let adminPage { return adminPage }
        let page = AdminPage(mode: mode, onChange: { [weak self] count, host in
            guard let self else { return }
            if let count, adminWaiting != count { adminWaiting = count }
            if adminHost != host { adminHost = host }
        }, onChatLink: { [weak self] url in self?.openLinks?([url]) })
        page.onLoaded = { [weak self] failed in if self?.adminFailed != failed { self?.adminFailed = failed } }
        adminPage = page
        return page
    }

    /// Shows the Admin page; one left on another Playa Pages page (a listing) goes back to /admin.
    func showAdmin() {
        showingDrafts = false
        showingAdmin = true
        admin.backToAdmin()
    }

    /// Test runs only: drops a page so the next one picks up a new fake count.
    func forgetPage(_ id: UUID) {
        guard mode == .test else { return }
        pages.removeValue(forKey: id)?.tearDown()
        failedLoads.remove(id)
    }

    func pageLoaded(_ id: UUID, failed: Bool) {
        guard failedLoads.contains(id) != failed else { return }
        if failed { failedLoads.insert(id) } else { failedLoads.remove(id) }
    }

    // MARK: Accounts

    /// View › Next and Previous Unread Account: +1 goes down the shelf, -1 up, wrapping around.
    func showNextUnread(_ step: Int) {
        if let id = UnreadCount.nextUnread(after: state.book.selectedID, step: step, counts: unread, in: state.book) { select(id) }
    }

    /// The line under the window title: type, unread count, and whether chats are hidden.
    func subtitle(for account: Account) -> String {
        ([account.kind.label, UnreadCount.headerText(unreadCount(account.id)), chatsHidden ? "chats hidden" : nil] as [String?])
            .compactMap { $0 }.joined(separator: " · ")
    }

    func select(_ id: UUID) {
        showingDrafts = false
        showingAdmin = false
        state.book.select(id)
        save()
        if staleAfterWake.remove(id) != nil { pages[id]?.reload() }
    }

    @discardableResult
    func addAccount(name: String, kind: AccountKind) throws -> Account {
        let account = try state.book.add(name: name, kind: kind)
        save()
        page(for: account)
        return account
    }

    func rename(_ id: UUID, to name: String) throws {
        try state.book.rename(id, to: name)
        if let account = state.book.account(id) { pages[id]?.renamed(account.name) }
        save()
    }

    func setKind(_ id: UUID, to kind: AccountKind) {
        state.book.setKind(id, to: kind)
        save()
    }

    func setMuted(_ id: UUID, _ muted: Bool) {
        state.book.setMuted(id, muted)
        save()
    }

    func setColor(_ id: UUID, _ color: AccountColor?) {
        state.book.setColor(id, color)
        save()
    }

    func setZoom(_ id: UUID, _ zoom: Double) {
        state.book.setZoom(id, zoom)
        pages[id]?.webView.pageZoom = state.book.account(id)?.zoom ?? 1
        save()
    }

    func move(_ id: UUID, to target: UUID) {
        state.book.move(id, to: target)
        save()
    }

    /// Move Up (-1) and Move Down (+1). Nothing happens at the ends.
    func move(_ id: UUID, by step: Int) {
        guard let target = state.book.neighbor(of: id, step) else { return }
        move(id, to: target)
    }

    /// Takes the account off the shelf and deletes its saved login. Other accounts are untouched.
    func remove(_ id: UUID) async {
        guard let account = state.book.remove(id) else { return }
        failedLoads.remove(id)
        pages.removeValue(forKey: id)?.tearDown()
        unread[id] = nil
        signedOut.remove(id)
        staleAfterWake.remove(id)
        state.pendingStoreRemovals.append(account.dataStoreID)
        save()
        if drafts.contains(where: { $0.account == id }) { setDrafts(drafts.filter { $0.account != id }) }
        updateDock()
        await removeStore(account.dataStoreID)
    }

    private func removeStore(_ storeID: UUID) async {
        // WebKit refuses while a page still uses the store, so give it a moment and try again (about 8 s in all:
        // with the Admin page open too, letting a page's process go takes longer than 3 s on the cloud Mac).
        for attempt in 0..<6 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 500_000_000 * UInt64(attempt)) }
            do {
                try await WKWebsiteDataStore.remove(forIdentifier: storeID)
                state.pendingStoreRemovals.removeAll { $0 == storeID }
                save()
                return
            } catch {
                continue
            }
        }
        NSLog("Chat Shelf: will retry deleting a removed account's data next launch")
    }

    private func removeLeftoverStores() async {
        for storeID in state.pendingStoreRemovals where !accounts.contains(where: { $0.dataStoreID == storeID }) {
            await removeStore(storeID)
        }
        // Never delete a store an account still uses.
        state.pendingStoreRemovals.removeAll { id in accounts.contains { $0.dataStoreID == id } }
    }

    // MARK: Unread counts

    func setUnread(_ count: Int, for id: UUID) {
        guard state.book.account(id) != nil, unread[id] != count else { return }
        unread[id] = count
        updateDock()
    }

    func updateDock() {
        guard updatesDock else { return }
        NSApp.dockTile.badgeLabel = UnreadCount.dockBadge(total: totalUnread)
    }

    // MARK: Notifications

    func received(_ notice: WebNotification, from id: UUID, kind: Notifier.Kind = .message) {
        guard let account = state.book.account(id) else { return }
        // Agents waiting for a message hear of it even during Quiet, Mute or with notifications off.
        if kind == .message {
            messageArrived(id, chat: notice.title)
            if drafts.contains(where: { $0.account == id }) { Task { await checkDrafts() } }
        }
        guard NotificationGate.shouldPost(state), !account.muted else {
            heldBack += 1
            return
        }
        notifier.post(notice, for: account, sound: NotificationGate.shouldPlaySound(state), kind: kind)
    }

    /// One notification each time an agent drafts a reply, held back like any other. Clicking it opens Drafts.
    func agentDrafted(_ agent: String, chat: String, in id: UUID) {
        guard let account = state.book.account(id), let notice = WebNotification(body: [
            "title": "\(agent) drafted a reply to \(chat)", "body": "\(account.name) · waiting in Drafts", "tag": "\(Notifier.draftTag)\(chat)",
        ]) else { return }
        received(notice, from: id, kind: .plain)
    }

    // MARK: Typing replies (never sending)

    /// Types a reply into a chat's message box: the notification's Reply, and Send on the Drafts page before it presses send.
    /// Refuses ("busy") when the box already has text. Nothing is sent here.
    func typeReply(_ raw: String, chat: String, in account: Account) async throws -> JSONObject {
        let text = Self.cleanReply(raw)
        guard !text.isEmpty else { throw AgentError.usage("--text is empty") }
        var result = try await ChatReader.inChat("draft", on: page(for: account), chat: chat, text: text)
        result["ok"] = nil
        return result
    }

    /// Reply typed in a notification: into that chat's box, then the window comes forward there so one Return sends it.
    /// `byJohn` false (a chatshelf:// link): the text never goes on the clipboard and the page doesn't get the keyboard.
    @discardableResult
    func replyFromNotification(_ text: String, chat: String, in id: UUID, waiting seconds: Int = 20, byJohn: Bool = true) async -> Bool {
        guard let account = state.book.account(id) else { return false }
        select(id)
        var failure: Error?
        // In line with agents, so two can't click different chats in one page at once. A page still loading
        // (after launch or wake) gets about 20 seconds before the reply goes to the clipboard instead.
        for attempt in 0..<seconds {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 1_000_000_000) }
            failure = await AgentRouter.oneAtATime { () async -> Error? in
                if !byJohn { self.releaseKeyboard?() }
                do {
                    // No text (a chatshelf:// link that only opens the chat): open it, as when John clicks it.
                    if text.isEmpty { _ = try await ChatReader.inChat("read", on: self.page(for: account), chat: chat, limit: 1) }
                    else { _ = try await self.typeReply(text, chat: chat, in: account) }
                } catch { return error }
                return nil
            }
            guard (failure as? AgentError)?.code == "not_ready" else { break }
        }
        if let failure, (failure as? AgentError)?.code == "sent" {
            // WhatsApp sent while it was typed: no clipboard copy, which would invite sending it twice.
            if let notice = WebNotification(body: ["title": "Part of your reply to \(chat) may have been sent",
                                                   "body": "Check the chat before you send anything else.", "tag": "reply-failed"]) {
                notifier.post(notice, for: account, sound: false, kind: .plain)
            }
        } else if failure != nil, text.isEmpty {
            if let notice = WebNotification(body: ["title": "Chat Shelf couldn't open the chat with \(chat)",
                                                   "body": (failure as? AgentError)?.message ?? "", "tag": "reply-failed"]) {
                notifier.post(notice, for: account, sound: false, kind: .plain)
            }
        } else if let failure {
            // Never lose what John typed: it goes on the clipboard (not in test runs), and a notice says why.
            if mode == .real, byJohn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            let reason = (failure as? AgentError)?.code == "busy" ? "The message box already has text." : "Chat Shelf couldn't find that chat's message box."
            if let notice = WebNotification(body: ["title": "Your reply wasn't typed into \(chat)",
                                                   "body": byJohn ? "\(reason) Your reply is on the clipboard." : reason, "tag": "reply-failed"]) {
                notifier.post(notice, for: account, sound: false, kind: .plain)
            }
        }
        NotificationCenter.default.post(name: .chatShelfShowWindow, object: byJohn ? pages[id]?.webView : nil,
                                        userInfo: byJohn ? nil : ["noKeyboard": true])
        return failure == nil
    }

    /// Settings › Agents: only John clears the link key, so `links key set` can put in a new one.
    func forgetLinkKey() {
        file.forgetLinkKey()
        logActivity(agent: "John", what: "Forgot the key for chatshelf:// links", account: "All accounts")
    }

    /// Set by the app: takes the keyboard away from every page, right before a chatshelf:// link types.
    var releaseKeyboard: (() -> Void)?

    /// The only account a chatshelf:// link may open.
    static let linkAccount = "Playa Pages"

    /// A chatshelf://chat link from Playa Pages' admin page on the Mac (John 2026-12-08: no confirmation box; links are signed
    /// instead). Any page or app can fire one, so a link that is unsigned, badly signed, expired or for another account is
    /// ignored without a word, only noted in Agent Activity. A signed one goes straight into the Playa Pages chat with that
    /// number, like a reply from a notification with the same guards (with no text it only opens the chat). Never sends,
    /// never the clipboard, and the page doesn't get the keyboard afterwards. Every link goes in Agent Activity.
    @discardableResult
    func openChatLink(_ url: URL, now: Date = Date()) async -> Bool {
        func log(_ what: String, _ account: String = "All accounts") { logActivity(agent: "Chat Shelf link", what: what, account: account) }
        let check = WebAddress.checkChatLink(url, key: file.loadLinkKey(), now: now)
        let asked: String, digits: String, raw: String
        switch check {
        case let .signed(account, phone, text): (asked, digits, raw) = (account, phone, text)
        case .unreadable: log("Ignored a link it couldn't read"); return false
        case .unsigned: log("Ignored an unsigned link"); return false
        case .badSignature: log("Ignored a link with a wrong signature"); return false
        case .expired: log("Ignored an expired link"); return false
        }
        let named = accounts.filter { $0.name.caseInsensitiveCompare(Self.linkAccount) == .orderedSame }
        guard asked.caseInsensitiveCompare(Self.linkAccount) == .orderedSame, named.count == 1, let account = named.first else {
            log(named.count > 1 ? "Ignored a link: more than one account is named \(Self.linkAccount)" : "Ignored a link for \"\(asked)\"")
            return false
        }
        let phone = DraftQueue.phone("+" + digits), text = Self.cleanReply(raw)
        // Comes forward at once, without the keyboard, so the click shows it worked while the link waits its turn behind agents
        // and the chat opens (John 2026-12-12: nothing showed for a while).
        select(account.id)
        NotificationCenter.default.post(name: .chatShelfShowWindow, object: nil, userInfo: ["noKeyboard": true])
        // A link that opens Chat Shelf gives WhatsApp up to a minute to load.
        let done = await replyFromNotification(text, chat: "+" + digits, in: account.id, waiting: 60, byJohn: false)
        log(text.isEmpty ? (done ? "Opened the chat with \(phone) from a link" : "Couldn't open the chat with \(phone) from a link")
            : (done ? "Typed a message into \(phone) from a link, not sent" : "Couldn't type a link's message into \(phone)"), account.name)
        return done
    }

    // MARK: Agents waiting for a message

    struct NewMessage { let account: UUID; let chat: String }

    /// Agents in `chatshelf wait`, by ticket, with the account they wait on (nil: any).
    private var messageWaiters: [UUID: (account: UUID?, done: (NewMessage?) -> Void)] = [:]

    /// The next message WhatsApp announces, or nil when the time runs out.
    func waitForMessage(in account: UUID?, seconds: Double) async -> NewMessage? {
        let ticket = UUID()
        return await withCheckedContinuation { done in
            messageWaiters[ticket] = (account, { done.resume(returning: $0) })
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                self.messageWaiters.removeValue(forKey: ticket)?.done(nil)
            }
        }
    }

    private func messageArrived(_ id: UUID, chat: String) {
        guard state.agentAccess else { return }
        for (ticket, waiter) in messageWaiters where waiter.account == nil || waiter.account == id {
            messageWaiters.removeValue(forKey: ticket)?.done(NewMessage(account: id, chat: chat))
        }
    }

    // MARK: Agent Activity

    func logActivity(agent: String, what: String, account: String, at time: Date = Date()) {
        activity = ActivityLog.adding(ActivityEntry(time: time, agent: agent, what: what, account: account), to: activity)
        do { try file.saveActivity(activity) } catch { NSLog("Chat Shelf: couldn't save Agent Activity: \(error.localizedDescription)") }
    }

    /// The page reported which screen it shows. One notification per sign-out, even during Quiet or Mute:
    /// a signed-out account gets no messages at all (silent during Quiet). Only the Notifications switch stops it.
    func setSignedIn(_ signedIn: Bool, for id: UUID) {
        guard let account = state.book.account(id), signedOut.contains(id) == signedIn else { return }
        guard !signedIn else {
            signedOut.remove(id)
            return
        }
        signedOut.insert(id)
        guard state.notificationsOn, let notice = WebNotification(body: [
            "title": "\(account.name) is signed out of WhatsApp",
            "body": "Open Chat Shelf and scan the code with your phone to link it again.",
            "tag": "signed-out",
        ]) else { return }
        notifier.post(notice, for: account, sound: state.soundOn && !account.muted && !state.quiet, kind: .notice)
    }

    func setQuiet(_ on: Bool) {
        state.quiet = on
        save()
    }

    func setNotifications(_ on: Bool) {
        state.notificationsOn = on
        save()
    }

    func setSound(_ on: Bool) {
        state.soundOn = on
        save()
    }

    // MARK: Settings

    func setMenuBarIcon(_ on: Bool) {
        state.menuBarIcon = on
        save()
    }

    func setShortcut(_ shortcut: KeyShortcut?) {
        state.shortcut = shortcut
        save()
    }

    func setAgentAccess(_ on: Bool) {
        state.agentAccess = on
        save()
        // Agents already waiting are let go; `wait` then answers with the access-off error.
        guard !on else { return }
        let waiting = messageWaiters.values
        messageWaiters = [:]
        waiting.forEach { $0.done(nil) }
    }

    /// Test runs keep their own switch, so they never add Chat Shelf to the Mac's login items.
    private var testOpensAtLogin = false

    /// Read from the Mac each time, so a change in System Settings › Login Items shows here too.
    var opensAtLogin: Bool {
        mode == .test ? testOpensAtLogin : SMAppService.mainApp.status == .enabled
    }

    func setOpensAtLogin(_ on: Bool) {
        guard mode == .real else { return testOpensAtLogin = on }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Chat Shelf: couldn't change Open at login: \(error.localizedDescription)")
        }
        // The Mac may want the person to allow it first.
        if on, SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    private func openFromNotification(_ id: UUID) {
        guard state.book.account(id) != nil else { return }
        select(id)
        NotificationCenter.default.post(name: .chatShelfShowWindow, object: nil)
    }

    // MARK: Appearance

    func setAppearance(_ choice: AppearanceChoice) {
        state.appearance = choice
        save()
        applyAppearance()
    }

    func applyAppearance() {
        guard mode == .real else { return }
        switch state.appearance {
        case .automatic: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    // MARK: Sleep and reload

    /// After sleep, the visible account reloads instead of hanging on a stale page.
    func didWake() {
        guard let id = state.book.selectedID else { return }
        pages[id]?.reload()
        staleAfterWake = Set(pages.keys).subtracting([id])
    }

    func reloadSelected() {
        if showingAdmin { return admin.reload() }
        guard let id = state.book.selectedID else { return }
        pages[id]?.reload()
    }

    // MARK: Saving

    private func save() {
        do { try file.save(state) } catch { NSLog("Chat Shelf: couldn't save the account list: \(error.localizedDescription)") }
    }

    /// Test runs only: deletes every account and the throwaway shelf file.
    func cleanUpTestRun() async {
        guard mode == .test else { return }
        for account in accounts { await remove(account.id) }
        // The page is let go before its store is deleted: WebKit refuses while a page still uses it.
        if let id = adminPage?.storeID {
            adminPage?.tearDown()
            adminPage = nil
            await removeStore(id)
        }
        try? FileManager.default.removeItem(at: file.directory)
        if updatesDock { NSApp.dockTile.badgeLabel = nil }
    }
}

extension ShelfModel: PageOwner {
    func pageNotified(_ notice: WebNotification, from id: UUID) { received(notice, from: id) }
}

extension Notification.Name {
    static let chatShelfShowWindow = Notification.Name("ChatShelfShowWindow")
}
