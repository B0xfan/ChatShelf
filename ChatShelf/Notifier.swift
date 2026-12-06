import AppKit
import UserNotifications

/// Shows WhatsApp Web's alerts as Mac notifications. Permission is asked the first time one
/// arrives, not at launch. Test runs only record what would have shown.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    struct Posted: Equatable {
        let accountID: UUID
        let notice: WebNotification
        let sound: Bool
    }

    private let live: Bool
    var onOpen: ((UUID) -> Void)?
    private(set) var posted: [Posted] = []

    init(live: Bool) {
        self.live = live
        super.init()
        if live { UNUserNotificationCenter.current().delegate = self }
    }

    func post(_ notice: WebNotification, for account: Account, sound: Bool) {
        guard live else {
            posted.append(Posted(accountID: account.id, notice: notice, sound: sound))
            return
        }
        let content = UNMutableNotificationContent()
        content.title = notice.title.isEmpty ? account.name : notice.title
        content.subtitle = "\(account.name) · \(account.kind.label)"
        content.body = notice.body
        content.threadIdentifier = account.id.uuidString
        content.userInfo = ["account": account.id.uuidString]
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

    /// Clicking a notification opens that account.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let text = response.notification.request.content.userInfo["account"] as? String,
              let id = UUID(uuidString: text) else { return }
        await MainActor.run { self.onOpen?(id) }
    }
}
