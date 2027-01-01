import Foundation

// MARK: - Model

struct ChatSummary: Identifiable, Equatable {
    let title: String
    let avatar: String
    let pinned: Bool
    let unread: Int
    /// WhatsApp chat ID (…@c.us, …@g.us, …@lid); empty if the page didn't expose it.
    var jid: String = ""

    var key: String { jid.isEmpty ? title : jid }
    var id: String { key }

    var initials: String {
        let parts = title.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map { String($0) }.joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }

    var shortName: String {
        String(title.split(separator: " ").first ?? Substring(title))
    }
}

struct ChatMessage: Identifiable, Equatable {
    let id: String
    let system: Bool
    let outgoing: Bool
    let text: String
    let media: Bool
    let time: String
    let sender: String
    let quote: String
    let status: String
    var attachment: MessageMedia? = nil
    /// The send date as WhatsApp Web writes it in `data-pre-plain-text` ("17.11.2026", "11/17/2026");
    /// empty when the bubble carries none (a sticker, a photo without a caption). See `DayDivider`.
    var day: String = ""
    /// WhatsApp Web shows only the start of a long text; the rest comes with `WebController.readMore`.
    var truncated = false
    var reactions: MessageReactions? = nil
}

/// The bridge sends a token for a message with no text; the label is built here so it follows
/// the app language. Raw values are the tokens `mediaKind()` in `Bridge.swift` returns.
enum MediaPlaceholder: String, CaseIterable {
    case document, audio, video, photo, sticker, message

    var label: String {
        switch self {
        case .document: return "📄 " + String(localized: "Document")
        case .audio: return "🎤 " + String(localized: "Voice message")
        case .video: return "🎬 " + String(localized: "Video")
        case .photo: return "📷 " + String(localized: "Photo")
        case .sticker: return "🏷️ " + String(localized: "Sticker")
        case .message: return "💬 " + String(localized: "Message")
        }
    }
}

extension ChatMessage {
    static func messageText(text: String, media: Bool, placeholder: String) -> String {
        guard text.isEmpty, media else { return text }
        return (MediaPlaceholder(rawValue: placeholder) ?? .message).label
    }

    /// An older album is several messages, so there is no single one to react to.
    var canReact: Bool { !system && canReply }

    /// The older album shape ("album-<id>-…-N", separate messages grouped by WhatsApp Web) has no Reply
    /// in WhatsApp's menu. The newer one (photos sent together, one message) does (live, 2026-12).
    var canReply: Bool { !(attachment?.isAlbum == true && id.hasPrefix("album-")) }

    /// The album's `index`th cell as a message of its own, with ID "<id>@<index>": the bridge opens
    /// that cell and the cache keeps it apart.
    func albumCell(_ index: Int) -> ChatMessage {
        ChatMessage(id: "\(id)@\(index)", system: system, outgoing: outgoing, text: "", media: true,
                    time: time, sender: sender, quote: "", status: status,
                    attachment: attachment?.albumCell(index), day: day)
    }
}

struct SearchResult: Identifiable, Equatable {
    let title: String
    let avatar: String
    let subtitle: String
    let kind: Kind

    var id: String { title }

    enum Kind: String {
        case chat, contact
    }
}

enum SearchStatus: Equatable {
    case idle, loading, done, failed
}
