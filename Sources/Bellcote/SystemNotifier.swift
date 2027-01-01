import AppKit
import UserNotifications

/// Optional Notification Center banners for new messages (off by default; the menu bar icon is the
/// main signal). macOS applies Focus and the user's notification settings on its own. Banners are
/// silent because WhatsApp Web already plays its own sound.
@MainActor final class SystemNotifier: NSObject, UNUserNotificationCenterDelegate {
    /// Called with the chat key and title when a banner is clicked.
    var onOpen: ((_ key: String, _ title: String) -> Void)?
    /// Called with the text typed into a banner's reply field.
    var onReply: ((_ key: String, _ title: String, _ text: String) -> Void)?

    nonisolated static let messageCategory = "message"
    nonisolated static let replyAction = "reply"

    private var center: UNUserNotificationCenter { .current() }

    override init() {
        super.init()
        center.delegate = self
        // In the foreground: WhatsApp Web takes text only in a focused window.
        let reply = UNTextInputNotificationAction(identifier: Self.replyAction, title: String(localized: "Reply"),
                                                  options: [.foreground],
                                                  textInputButtonTitle: String(localized: "Send"),
                                                  textInputPlaceholder: String(localized: "Type a message"))
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.messageCategory, actions: [reply],
                                                                 intentIdentifiers: [])])
    }

    /// Asks macOS for permission the first time; answers whether banners are allowed.
    nonisolated static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional: return true
        case .denied: return false
        default: return (try? await center.requestAuthorization(options: [.alert])) ?? false
        }
    }

    nonisolated static func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// `canReply` only when `key` is a chat ID: a name may belong to more than one chat.
    func post(_ msg: IncomingNotification, key: String, showsPreview: Bool, canReply: Bool) {
        let made = SystemNotificationContent.make(title: msg.title, body: msg.body, tag: key, showsPreview: showsPreview)
        let content = UNMutableNotificationContent()
        content.title = made.title
        content.body = made.body
        content.threadIdentifier = made.threadID
        if canReply { content.categoryIdentifier = Self.messageCategory }
        content.userInfo = ["key": key, "title": msg.title]
        let id = msg.id.isEmpty ? UUID().uuidString : msg.id
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// A banner reply that wasn't sent while the popover is closed; a click opens the chat, where the text waits.
    func postReplyFailed(key: String, title: String, reason: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = reason
        content.threadIdentifier = key
        content.userInfo = ["key": key, "title": title]
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// Removes one chat's banners, after a reply to it; the other chats' banners haven't been seen yet.
    func removeDelivered(chat key: String) {
        center.getDeliveredNotifications { delivered in
            let ids = delivered.filter { $0.request.content.userInfo["key"] as? String == key }.map(\.request.identifier)
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
        }
    }

    /// Opening the popover shows the messages, so the banners are no longer needed.
    func removeDelivered() {
        center.removeAllDeliveredNotifications()
    }

    /// Bellcote's own page in System Settings → Notifications (`id` opens it instead of the app list).
    static let systemSettingsURL = settingsURL(bundleID: AppIdentity.bundleID)

    nonisolated static func settingsURL(bundleID: String) -> URL {
        var parts = URLComponents(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!
        parts.queryItems = [URLQueryItem(name: "id", value: bundleID)]
        return parts.url!
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let key = info["key"] as? String ?? ""
        let title = info["title"] as? String ?? ""
        let reply = (response as? UNTextInputNotificationResponse)?.userText
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if reply.isEmpty { self.onOpen?(key, title) } else { self.onReply?(key, title, reply) }
            }
        }
        completionHandler()
    }

    /// Shows banners even while Bellcote is the active app (the Settings window is open).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}
