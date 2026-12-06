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

    let mode: RunMode
    let file: ShelfFile
    let notifier: Notifier
    private(set) var pages: [UUID: AccountPage] = [:]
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
        notifier.onOpen = { [weak self] id in self?.openFromNotification(id) }
    }

    var accounts: [Account] { state.book.accounts }
    var selected: Account? { state.book.selected }
    var totalUnread: Int { UnreadCount.total(unread, in: state.book) }

    func unreadCount(_ id: UUID) -> Int { unread[id] ?? 0 }

    /// Creates every account's page so unread badges keep updating in the background.
    func start() async {
        await removeLeftoverStores()
        for account in accounts { _ = page(for: account) }
        applyAppearance()
        updateDock()
    }

    @discardableResult
    func page(for account: Account) -> AccountPage {
        if let page = pages[account.id] { return page }
        let page = AccountPage(account: account, mode: mode, model: self, fakeUnread: fakeUnread[account.id] ?? 0)
        pages[account.id] = page
        page.load()
        return page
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
        updateDock()
        await removeStore(account.dataStoreID)
    }

    private func removeStore(_ storeID: UUID) async {
        // WebKit refuses while a page still uses the store, so give it a moment and try again.
        for attempt in 0..<4 {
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

    func received(_ notice: WebNotification, from id: UUID) {
        guard let account = state.book.account(id) else { return }
        guard NotificationGate.shouldPost(state), !account.muted else {
            heldBack += 1
            return
        }
        notifier.post(notice, for: account, sound: NotificationGate.shouldPlaySound(state))
    }

    /// The page reported which screen it shows. One notification per sign-out, even during Quiet or Mute:
    /// a signed-out account gets no messages at all. Only the Notifications switch stops it.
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
        notifier.post(notice, for: account, sound: state.soundOn && !account.muted)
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
        try? FileManager.default.removeItem(at: file.directory)
        if updatesDock { NSApp.dockTile.badgeLabel = nil }
    }
}

extension Notification.Name {
    static let chatShelfShowWindow = Notification.Name("ChatShelfShowWindow")
}
