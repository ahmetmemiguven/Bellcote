import AppKit
import UserNotifications

/// Optional Notification Center banners for new messages (off by default; the menu bar icon is the
/// main signal). macOS applies Focus and the user's notification settings on its own. Banners are
/// silent because WhatsApp Web already plays its own sound.
@MainActor final class SystemNotifier: NSObject, UNUserNotificationCenterDelegate {
    /// Called with the chat key and title when a banner is clicked.
    var onOpen: ((_ key: String, _ title: String) -> Void)?

    private var center: UNUserNotificationCenter { .current() }

    override init() {
        super.init()
        center.delegate = self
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

    func post(_ msg: IncomingNotification, key: String, showsPreview: Bool) {
        let made = SystemNotificationContent.make(title: msg.title, body: msg.body, tag: key, showsPreview: showsPreview)
        let content = UNMutableNotificationContent()
        content.title = made.title
        content.body = made.body
        content.threadIdentifier = made.threadID
        content.userInfo = ["key": key, "title": msg.title]
        let id = msg.id.isEmpty ? UUID().uuidString : msg.id
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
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
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.onOpen?(key, title) }
        }
        completionHandler()
    }

    /// Shows banners even while Bellcote is the active app (the Customization window is open).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}
