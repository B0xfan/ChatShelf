import UIKit
import WebKit

/// The iPhone app's state: accounts, their pages, unread counts, Quiet and the settings.
/// The iPhone's version of the Mac's ShelfModel, without agents, the Dock, the menu bar or login items.
@MainActor
final class PhoneModel: ObservableObject, PageOwner {
    enum Sheet: String, Identifiable { case add, settings; var id: String { rawValue } }

    @Published private(set) var state: ShelfState
    @Published private(set) var unread: [UUID: Int] = [:]
    @Published private(set) var failedLoads: Set<UUID> = []
    /// Accounts whose page shows WhatsApp's sign-in screen. Cleared once the chat list shows.
    @Published private(set) var signedOut: Set<UUID> = []
    /// Accounts whose page shows an open chat (full screen, no account bar) rather than the chat list.
    @Published private(set) var openChats: Set<UUID> = []
    @Published var chatsHidden = false
    /// The chat list as it looked when Chat Shelf was last left, shown over a page until WhatsApp's own list is back,
    /// so the app opens straight to the chats after iPhone has closed it (John, 2026-12-09).
    @Published private(set) var stillPictures: [UUID: UIImage] = [:]
    @Published var sheet: Sheet?
    @Published var renaming: Account?
    @Published var removing: Account?

    let mode: RunMode
    let file: ShelfFile
    let notifier: Notifier
    private(set) var pages: [UUID: AccountPage] = [:]
    /// Alerts Quiet, Mute or the alerts switch held back (for the self-test).
    private(set) var heldBack = 0
    /// Test runs only: the unread count each fake page starts with.
    var fakeUnread: [UUID: Int] = [:]
    /// Screenshots only: the name the Add sheet starts with.
    var addPreset: String?

    init(mode: RunMode, file: ShelfFile, notifier: Notifier) {
        self.mode = mode
        self.file = file
        self.notifier = notifier
        state = file.load()
        notifier.onOpen = { [weak self] id in self?.select(id) }
        Diary.note("app started")
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            Diary.note("memory warning")
        }
    }

    var accounts: [Account] { state.book.accounts }
    var selected: Account? { state.book.selected }
    func unreadCount(_ id: UUID) -> Int { unread[id] ?? 0 }
    func zoom(_ id: UUID) -> Double { state.book.account(id)?.zoom ?? 1 }

    /// Creates every account's page so unread counts keep updating while another account shows.
    func start() async {
        for storeID in state.pendingStoreRemovals where !accounts.contains(where: { $0.dataStoreID == storeID }) {
            await removeStore(storeID)
        }
        state.pendingStoreRemovals.removeAll { id in accounts.contains { $0.dataStoreID == id } }
        save()
        for account in accounts { page(for: account) }
    }

    @discardableResult
    func page(for account: Account) -> AccountPage {
        if let page = pages[account.id] { return page }
        let page = AccountPage(account: account, mode: mode, model: self, fakeUnread: fakeUnread[account.id] ?? 0)
        pages[account.id] = page
        page.load()
        return page
    }

    // MARK: Accounts

    func select(_ id: UUID) {
        state.book.select(id)
        save()
    }

    @discardableResult
    func addAccount(name: String, kind: AccountKind, color: AccountColor) throws -> Account {
        let account = try state.book.add(name: name, kind: kind)
        // The kind's own color is kept as "none", so changing the kind later changes the color with it, as on the Mac.
        if color != account.tileColor { state.book.setColor(account.id, color) }
        save()
        page(for: account)
        return account
    }

    func rename(_ id: UUID, to name: String) throws {
        try state.book.rename(id, to: name)
        if let account = state.book.account(id) { pages[id]?.renamed(account.name) }
        save()
    }

    func setKind(_ id: UUID, to kind: AccountKind) { state.book.setKind(id, to: kind); save() }
    func setMuted(_ id: UUID, _ muted: Bool) { state.book.setMuted(id, muted); save() }
    func setColor(_ id: UUID, _ color: AccountColor?) { state.book.setColor(id, color); save() }

    func setZoom(_ id: UUID, _ zoom: Double) {
        state.book.setZoom(id, zoom)
        pages[id]?.setZoom(state.book.account(id)?.zoom ?? 1)
        save()
    }

    /// Move Left (-1) and Move Right (+1). Nothing happens at the ends.
    func move(_ id: UUID, by step: Int) {
        guard let target = state.book.neighbor(of: id, step) else { return }
        state.book.move(id, to: target)
        save()
    }

    func reload(_ id: UUID) { pages[id]?.reload() }

    /// Presses WhatsApp's own New chat button, which sits in its hidden top bar.
    func newChat(_ id: UUID) { pages[id]?.webView.evaluateJavaScript("window.chatShelfNewChat && chatShelfNewChat()") }

    /// Takes the account off the shelf and deletes its saved login. Other accounts are untouched.
    func remove(_ id: UUID) async {
        guard let account = state.book.remove(id) else { return }
        pages.removeValue(forKey: id)?.tearDown()
        unread[id] = nil
        forgetPicture(id)
        failedLoads.remove(id)
        signedOut.remove(id)
        openChats.remove(id)
        state.pendingStoreRemovals.append(account.dataStoreID)
        save()
        await removeStore(account.dataStoreID)
    }

    private func removeStore(_ storeID: UUID) async {
        // WebKit refuses while a page still uses the store, so give it a moment and try again.
        for attempt in 0..<4 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 500_000_000 * UInt64(attempt)) }
            guard (try? await WKWebsiteDataStore.remove(forIdentifier: storeID)) != nil else { continue }
            state.pendingStoreRemovals.removeAll { $0 == storeID }
            save()
            return
        }
        NSLog("Chat Shelf: will retry deleting a removed account's data next launch")
    }

    // MARK: What the pages report

    func setUnread(_ count: Int, for id: UUID) {
        guard state.book.account(id) != nil, unread[id] != count else { return }
        unread[id] = count
    }

    func pageLoaded(_ id: UUID, failed: Bool) {
        // A page that starts over (first load, or after iPhone ended it in the background) shows the kept picture meanwhile.
        if failed { stillPictures[id] = nil } else { showStill(for: id) }
        guard failedLoads.contains(id) != failed else { return }
        if failed { failedLoads.insert(id) } else { failedLoads.remove(id) }
    }

    func pageNotified(_ notice: WebNotification, from id: UUID) {
        guard let account = state.book.account(id) else { return }
        guard NotificationGate.shouldPost(state), !account.muted else {
            heldBack += 1
            return
        }
        notifier.post(notice, for: account, sound: NotificationGate.shouldPlaySound(state))
    }

    func setChatOpen(_ open: Bool, for id: UUID) {
        guard state.book.account(id) != nil, openChats.contains(id) != open else { return }
        if open { openChats.insert(id) } else { openChats.remove(id) }
    }

    /// Accounts seen signed in since launch.
    private var wasSignedIn: Set<UUID> = []

    /// One alert when a signed-in account gets signed out, even during Quiet or Mute (silent then): a signed-out
    /// account gets no messages at all. A new account starting on the sign-in screen isn't news, so no alert.
    func setSignedIn(_ signedIn: Bool, for id: UUID) {
        guard let account = state.book.account(id) else { return }
        // A moment after the list is back, for the page to switch to phone width under the picture.
        if signedIn {
            weak let picture = stillPictures[id]
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 600_000_000)
                if let self, self.stillPictures[id] === picture { self.stillPictures[id] = nil }
            }
        } else {
            forgetPicture(id)
        }
        if signedIn { wasSignedIn.insert(id) }
        guard signedOut.contains(id) == signedIn else { return }
        guard !signedIn else {
            signedOut.remove(id)
            return
        }
        signedOut.insert(id)
        guard state.notificationsOn, wasSignedIn.contains(id), let notice = WebNotification(body: [
            "title": "\(account.name) is signed out of WhatsApp",
            "body": "Open Chat Shelf and sign in again with Log in with phone number.",
            "tag": "signed-out",
        ]) else { return }
        notifier.post(notice, for: account, sound: state.soundOn && !account.muted && !state.quiet, kind: .notice)
    }

    // MARK: Settings

    func setQuiet(_ on: Bool) { state.quiet = on; save() }
    func setNotifications(_ on: Bool) { state.notificationsOn = on; save() }
    func setSound(_ on: Bool) { state.soundOn = on; save() }
    func setAppearance(_ choice: AppearanceChoice) { state.appearance = choice; save() }
    func setHideWhenLeaving(_ on: Bool) { state.hideWhenLeaving = on; save() }

    /// True while the cover is only for a pause (Control Center, a permission prompt), not for leaving the app.
    private var pauseCover = false
    private var active = true

    /// Called as Chat Shelf stops being active. Covers at once, since the app switcher shows the app before it
    /// goes to the background; a pause that ends without leaving the app takes the cover off again.
    func leaving(background: Bool) {
        Diary.note(background ? "left app" : "paused")
        // Only on the way out: coming back passes through this pause too, when the page may be blank or reloading.
        if !background, active { keepPicture() }
        active = false
        if background, !signedOut.isEmpty { keepRunning() }
        guard state.hideWhenLeaving else { return }
        if background { pauseCover = false } else if !chatsHidden { pauseCover = true }
        chatsHidden = true
    }

    func cameBack() {
        Diary.note("came back")
        active = true
        if pauseCover { chatsHidden = false }
        pauseCover = false
        endKeepRunning()
    }

    /// While an account is still signing in, asks iPhone for its short grace time (about 30 seconds) after Chat Shelf
    /// leaves the screen, so WhatsApp's page can finish linking while the code is typed into WhatsApp on the same phone.
    private(set) var keepRunningTask: UIBackgroundTaskIdentifier = .invalid

    private func keepRunning() {
        guard keepRunningTask == .invalid else { return }
        keepRunningTask = UIApplication.shared.beginBackgroundTask(withName: "Finish WhatsApp linking") { [weak self] in
            self?.endKeepRunning()
        }
    }

    private func endKeepRunning() {
        guard keepRunningTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(keepRunningTask)
        keepRunningTask = .invalid
    }

    // MARK: The picture kept for the next start

    private func pictureFile(_ id: UUID) -> URL {
        // Test runs keep theirs with the throwaway shelf file.
        (mode == .real ? URL.cachesDirectory : file.directory).appending(path: "last-screen-\(id.uuidString).png")
    }

    /// The selected account's chat list, taken as Chat Shelf pauses (before it leaves). Only the live list: not an open chat
    /// (the next start opens on the list), the sign-in page, an error, or a picture still showing.
    private func keepPicture() {
        guard let account = selected, let page = pages[account.id], !openChats.contains(account.id), !signedOut.contains(account.id),
              wasSignedIn.contains(account.id), !failedLoads.contains(account.id), stillPictures[account.id] == nil,
              !page.webView.isLoading else { return }
        let id = account.id, file = pictureFile(id)
        page.webView.takeSnapshot(with: nil) { [weak self] image, _ in
            guard let self, let image, let data = image.pngData(), self.state.book.account(id) != nil, !self.signedOut.contains(id) else { return }
            // Unreadable while the iPhone is locked, like the app switcher's own picture.
            do { try data.write(to: file, options: [.atomic, .completeFileProtection]) } catch { NSLog("Chat Shelf: couldn't keep the chat list picture: \(error.localizedDescription)") }
        }
    }

    /// Read from the file each time, so no picture is held in memory while none shows.
    private func showStill(for id: UUID) {
        guard let picture = UIImage(contentsOfFile: pictureFile(id).path) else { return }
        stillPictures[id] = picture
        // WhatsApp's list may already be there when the page finishes loading, its report already sent: then no picture.
        pages[id]?.webView.evaluateJavaScript("!!document.getElementById('pane-side')") { [weak self, weak picture] there, _ in
            if there as? Bool == true, let self, self.stillPictures[id] === picture { self.stillPictures[id] = nil }
        }
        // shortcut: gone after 30 seconds even if WhatsApp never reports its list, so a stuck page shows as it is.
        Task { [weak self, weak picture] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            if let self, self.stillPictures[id] === picture { self.stillPictures[id] = nil }
        }
    }

    private func forgetPicture(_ id: UUID) {
        stillPictures[id] = nil
        try? FileManager.default.removeItem(at: pictureFile(id))
    }

    private func save() {
        do { try file.save(state) } catch { NSLog("Chat Shelf: couldn't save the account list: \(error.localizedDescription)") }
    }

    /// Test runs only: deletes every account and the throwaway shelf file.
    func cleanUpTestRun() async {
        guard mode == .test else { return }
        for account in accounts { await remove(account.id) }
        try? FileManager.default.removeItem(at: file.directory)
    }
}

/// Real runs only: a few lines of times and event names (no chat text) in the app's Documents folder, to see why
/// WhatsApp sometimes loads again after coming back to Chat Shelf. Read with `devicectl device copy from`.
enum Diary {
    static let file = URL.documentsDirectory.appending(path: "diary.txt")

    static func note(_ event: String) {
        guard RunMode.current == .real else { return }
        let line = Date().ISO8601Format() + " " + event + "\n"
        // Starts over past 100 KB so it never grows without end.
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        if size < 100_000, let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: file)
        }
    }
}
