import CoreGraphics
import Foundation

/// Bound to its chat: hidden after a chat switch, so it never goes out as a reply to someone else.
struct ReplyTarget: Equatable {
    let messageID: String
    let chatKey: String
    let author: String
    let excerpt: String
    /// Replying to your own message (decided by direction, not by the author's name).
    let isOwn: Bool

    static var ownAuthor: String { String(localized: "You", comment: "Author of your own message in the reply bar and media viewer.") }

    static func make(_ msg: ChatMessage, chatKey: String, chatTitle: String) -> ReplyTarget {
        let author = msg.outgoing ? ownAuthor : (msg.sender.isEmpty ? chatTitle : msg.sender)
        return ReplyTarget(messageID: msg.id, chatKey: chatKey, author: author, excerpt: excerpt(of: msg),
                           isOwn: msg.outgoing)
    }

    static func excerpt(of msg: ChatMessage) -> String {
        let firstLine = msg.media ? "" : msg.text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        if !firstLine.isEmpty { return firstLine }
        return msg.attachment?.label ?? String(localized: "Media")
    }
}

/// The axis locks on the first movement; vertical scrolling is left to the list.
struct ReplySwipe: Equatable {
    static let threshold: CGFloat = 56
    static let maxOffset: CGFloat = 80

    enum Axis: Equatable { case undecided, horizontal, vertical }

    private(set) var axis: Axis = .undecided
    private(set) var travel: CGFloat = 0

    var offset: CGFloat {
        let t = max(0, travel)
        guard t > Self.threshold else { return t }
        let extra = (t - Self.threshold) * 0.35
        return min(Self.maxOffset, Self.threshold + extra)
    }

    var armed: Bool { axis == .horizontal && travel >= Self.threshold }

    mutating func begin() {
        axis = .undecided
        travel = 0
    }

    mutating func move(dx: CGFloat, dy: CGFloat) -> Bool {
        if axis == .undecided {
            guard abs(dx) >= 0.5 || abs(dy) >= 0.5 else { return false }
            axis = abs(dx) > abs(dy) ? .horizontal : .vertical
        }
        guard axis == .horizontal else { return false }
        travel = min(Self.maxOffset * 3, max(-20, travel + dx))
        return true
    }

    mutating func end() -> Bool {
        let fire = armed
        axis = .undecided
        travel = 0
        return fire
    }
}
