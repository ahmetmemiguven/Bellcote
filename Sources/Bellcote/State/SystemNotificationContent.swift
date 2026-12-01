import Foundation

/// What a Notification Center banner for a new message shows. With previews off, only the chat
/// name appears, so a shared screen or the lock screen doesn't show the text.
struct SystemNotificationContent: Equatable {
    var title: String
    var body: String
    /// Groups a chat's banners together in Notification Center.
    var threadID: String

    static func make(title: String, body: String, tag: String, showsPreview: Bool) -> SystemNotificationContent {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = showsPreview && !trimmed.isEmpty
            ? trimmed
            : String(localized: "New message", comment: "Notification Center banner body when message previews are off.")
        return SystemNotificationContent(title: title, body: shown, threadID: tag.isEmpty ? title : tag)
    }
}
