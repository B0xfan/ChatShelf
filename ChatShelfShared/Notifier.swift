import Foundation
import UserNotifications

/// Shows WhatsApp Web's alerts as Mac notifications. Permission is asked the first time one
/// arrives, not at launch. Test runs only record what would have shown.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    /// A message from WhatsApp gets the Reply button. A notice (signed out) keeps the account line;
    /// a plain one (an agent typed a reply) names the account in its body instead.
    enum Kind: Equatable { case message, notice, plain }

    struct Posted: Equatable {
        let accountID: UUID
        let notice: WebNotification
        let sound: Bool
        var kind = Kind.message
    }

    static let messageCategory = "message"
    static let replyAction = UNTextInputNotificationAction(identifier: "reply", title: "Reply", options: [.foreground],
                                                           textInputButtonTitle: "Reply", textInputPlaceholder: "Message")

    private let live: Bool
    var onOpen: ((UUID) -> Void)?
    /// A notification tagged with this (an agent drafted a reply) opens the Drafts page instead of the account.
    static let draftTag = "draft-"
    var onOpenDrafts: (() -> Void)?
    /// Reply typed in a notification: account, chat, text.
    var onReply: ((UUID, String, String) -> Void)?
    private(set) var posted: [Posted] = []

    init(live: Bool) {
        self.live = live
        super.init()
        guard live else { return }
        UNUserNotificationCenter.current().delegate = self
        // Reply from a notification types into the chat, which only the Mac can do.
        #if os(macOS)
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: Self.messageCategory, actions: [Self.replyAction], intentIdentifiers: []),
        ])
        #endif
    }

    func post(_ notice: WebNotification, for account: Account, sound: Bool, kind: Kind = .message) {
        guard live else {
            posted.append(Posted(accountID: account.id, notice: notice, sound: sound, kind: kind))
            return
        }
        let content = UNMutableNotificationContent()
        content.title = notice.title.isEmpty ? account.name : notice.title
        // The agent notice already names the account in its body.
        if kind != .plain { content.subtitle = "\(account.name) · \(account.kind.label)" }
        content.body = notice.body
        content.threadIdentifier = account.id.uuidString
        // WhatsApp titles a message's notification with its chat's name.
        content.userInfo = ["account": account.id.uuidString, "chat": notice.title, "drafts": notice.tag.hasPrefix(Self.draftTag)]
        if kind == .message, !notice.title.isEmpty { content.categoryIdentifier = Self.messageCategory }
        if sound { content.sound = .default }
        // WhatsApp tags each alert with its chat, so a newer alert for the same chat replaces the older one.
        let id = notice.tag.isEmpty ? UUID().uuidString : "\(account.id.uuidString)-\(notice.tag)"
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            } else if settings.authorizationStatus == .denied {
                return
            }
            try? await center.add(request)
        }
    }

    /// What macOS allows Chat Shelf to show: "allowed", "denied", "not_asked_yet", or "test" in test runs.
    func permission() async -> String {
        guard live else { return "test" }
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return "allowed"
        case .denied: return "denied"
        case .notDetermined: return "not_asked_yet"
        @unknown default: return "unknown"
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// Clicking a notification opens that account; Reply types the text into that chat's message box.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let text = info["account"] as? String, let id = UUID(uuidString: text) else { return }
        let chat = info["chat"] as? String ?? ""
        let reply = (response as? UNTextInputNotificationResponse)?.userText ?? ""
        let drafts = info["drafts"] as? Bool == true
        await MainActor.run {
            if drafts, let open = self.onOpenDrafts { open() } else if reply.isEmpty || chat.isEmpty { self.onOpen?(id) } else { self.onReply?(id, chat, reply) }
        }
    }
}
