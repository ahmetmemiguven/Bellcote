import Foundation

enum AccessibilityText {
    static func unread(_ count: Int) -> String {
        count > 99 ? String(localized: "More than 99 unread messages")
            : String(localized: "\(count) unread messages")
    }

    // MARK: Menu bar

    static func menuBar(unread: Int, latestSender: String?, loggedIn: Bool) -> String {
        guard loggedIn else { return String(localized: "Bellcote, WhatsApp not connected") }
        guard unread > 0 else { return String(localized: "Bellcote, no unread messages") }
        let count = Self.unread(unread)
        guard let sender = latestSender, !sender.isEmpty else {
            return String(localized: "Bellcote, \(count)", comment: "Menu bar item label; the argument is the unread count, e.g. “3 unread messages”.")
        }
        return String(localized: "Bellcote, \(count), latest from \(sender)", comment: "Menu bar item label: unread count, then the latest sender's name.")
    }

    static func openChatAction(_ title: String) -> String { String(localized: "Open chat with \(title)") }

    // MARK: Strip

    static func bubbleValue(_ chat: ChatSummary, shortcut: String?, typing: TypingStatus? = nil) -> String {
        var parts: [String] = []
        if let typing { parts.append(typing.label) }
        if chat.unread > 0 { parts.append(unread(chat.unread)) }
        if chat.pinned { parts.append(String(localized: "pinned", comment: "Accessibility value of a pinned chat bubble.")) }
        if let shortcut { parts.append(String(localized: "shortcut \(shortcut)", comment: "Accessibility value: the chat's keyboard shortcut, e.g. ⌘2.")) }
        return parts.joined(separator: ", ")
    }

    // MARK: Messages

    static func status(_ status: String) -> String {
        switch status {
        case "read": return String(localized: "read", comment: "Message status: the recipient has read it.")
        case "delivered": return String(localized: "delivered", comment: "Message status.")
        case "pending": return String(localized: "sending", comment: "Message status: not sent yet.")
        default: return String(localized: "sent", comment: "Message status.")
        }
    }

    static func voice(_ phase: VoicePlayer.Phase, length: TimeInterval) -> String {
        switch phase {
        case .loading: return String(localized: "Loading", comment: "Accessibility value: a voice message is being fetched.")
        case .playing: return String(localized: "Playing", comment: "Accessibility value of a voice message.")
        case .paused: return String(localized: "Paused", comment: "Accessibility value of a voice message.")
        case .idle:
            return length > 0 ? Duration.seconds(length).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)) : ""
        }
    }

    static func message(_ msg: ChatMessage) -> String {
        let text = msg.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var out: String
        if msg.outgoing {
            out = String(localized: "You: \(text)", comment: "Accessibility label of your own message.")
        } else {
            out = msg.sender.isEmpty ? text : "\(msg.sender): \(text)"
        }
        if !msg.quote.isEmpty {
            out = String(localized: "\(out). Reply to: \(msg.quote)", comment: "Accessibility label: a message, then the message it replies to.")
        }
        var meta: [String] = []
        if !msg.time.isEmpty { meta.append(msg.time) }
        if msg.outgoing { meta.append(status(msg.status)) }
        if !meta.isEmpty { out += ". " + meta.joined(separator: ", ") }
        return out
    }

    static func reactions(_ reactions: MessageReactions) -> String {
        String(localized: "Reactions: \(reactions.emoji.joined(separator: " ")), \(reactions.count)",
               comment: "Accessibility label: the emoji people reacted with, then how many reacted.")
    }

    // MARK: Search

    static func searchRow(title: String, subtitle: String) -> String {
        subtitle.isEmpty ? title : "\(title), \(subtitle)"
    }

    static func searchSelection(title: String, index: Int, count: Int) -> String {
        "\(title), \(index + 1) / \(count)"
    }

    static func searchResults(count: Int) -> String {
        count == 0 ? String(localized: "No results") : String(localized: "\(count) results")
    }
}
