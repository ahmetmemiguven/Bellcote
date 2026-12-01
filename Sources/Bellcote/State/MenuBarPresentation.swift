import Foundation

struct MenuBarPresentation: Equatable {
    var title: String
    var accented: Bool
    var avatars: [ChatSummary] = []

    static let maxAvatars = 5

    /// The icon widens to show `preview` for a few seconds, on top of whichever mode is chosen:
    /// fill keeps its accent color and the avatar stack narrows to the sender's avatar. The avatar
    /// already says who wrote, so next to a known chat's avatar only the message shows.
    static func showing(_ preview: MessagePreview?, over base: MenuBarPresentation,
                        mode: NotificationMode, chats: [ChatSummary]) -> MenuBarPresentation {
        guard let preview else { return base }
        var out = base
        out.title = " " + preview.line
        if mode == .avatar {
            if let chat = chats.first(where: { $0.key == preview.key }) {
                out.avatars = [chat]
                let message = preview.message
                if !message.isEmpty { out.title = " " + message }
            } else {
                out.avatars = [ChatSummary(title: preview.sender, avatar: "", pinned: false, unread: 0)]
            }
        }
        return out
    }

    static func senderKey(tag: String, title: String, chats: [ChatSummary]) -> String {
        if !tag.isEmpty, chats.contains(where: { $0.jid == tag }) { return tag }
        if let chat = chats.first(where: { $0.title == title }), chat.jid.isEmpty || tag.isEmpty {
            return chat.key
        }
        return tag.isEmpty ? title : tag
    }

    static func recording(sender: String, in senders: [String]) -> [String] {
        senders.filter { $0 != sender } + [sender]
    }

    /// `newSenders`: keys of chats that notified since the popover was last opened (deduplicated).
    /// Chats that were already unread before don't count, matching the badge's meaning of "new".
    static func make(mode: NotificationMode, unread: Int,
                     newSenders: [String], senderTitles: [String: String] = [:],
                     chats: [ChatSummary], labelSender: String?) -> MenuBarPresentation {
        let count = unread > 0 ? " \(unread > 99 ? "99+" : String(unread))" : ""
        switch mode {
        case .badge:
            return MenuBarPresentation(title: count, accented: false, avatars: [])
        case .label:
            if unread > 0, let sender = labelSender, !sender.isEmpty {
                return MenuBarPresentation(title: " \(sender)", accented: false, avatars: [])
            }
            return MenuBarPresentation(title: count, accented: false, avatars: [])
        case .fill:
            return MenuBarPresentation(title: "", accented: unread > 0, avatars: [])
        case .avatar:
            if unread > 0, !newSenders.isEmpty {
                let stack = newSenders.suffix(maxAvatars).map { key in
                    chats.first(where: { $0.key == key })
                        ?? senderTitles[key].flatMap { t in chats.first(where: { $0.title == t && $0.jid.isEmpty }) }
                        ?? ChatSummary(title: senderTitles[key] ?? key, avatar: "", pinned: false, unread: 0)
                }
                return MenuBarPresentation(title: "", accented: false, avatars: stack)
            }
            return MenuBarPresentation(title: count, accented: false, avatars: [])
        }
    }
}

/// A new message shown next to the menu bar icon for a short time, in every notification mode.
struct MessagePreview: Equatable {
    /// `MenuBarPresentation.senderKey` of the chat, so a click opens it.
    var key: String
    var sender: String
    var text: String

    /// Characters for the sender and for the message, each counting its ellipsis, so the preview
    /// never crowds the menu bar (and the notch) on a small screen.
    static let maxLength = 8
    static let durations = [3, 5, 8, 12]
    static let defaultDuration = 5

    /// "Alex: On my w…", on one line, with the sender and the message each cut with an ellipsis.
    var line: String { Self.line(sender: sender, text: text) }

    /// The message alone, for next to the sender's avatar: it gets the sender's characters too.
    var message: String { Self.line(sender: "", text: text, maxLength: 2 * Self.maxLength) }

    static func line(sender: String, text: String, maxLength: Int = maxLength) -> String {
        func oneLine(_ s: String) -> String {
            s.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        }
        func cut(_ s: String) -> String {
            guard s.count > maxLength, maxLength > 1 else { return s }
            return s.prefix(maxLength - 1).trimmingCharacters(in: .whitespaces) + "…"
        }
        let name = cut(oneLine(sender)), body = cut(oneLine(text))
        return body.isEmpty ? name : (name.isEmpty ? body : "\(name): \(body)")
    }

    static func validDuration(_ seconds: Int) -> Int {
        durations.contains(seconds) ? seconds : defaultDuration
    }
}
