import Foundation

/// The emoji reactions on a message, as WhatsApp Web shows them in the bubble's corner.
struct MessageReactions: Equatable {
    /// The different emoji, most used first (WhatsApp shows at most a few).
    let emoji: [String]
    /// How many people reacted.
    let count: Int

    /// The six WhatsApp offers first.
    static let quick = ["👍", "❤️", "😂", "😮", "😢", "🙏"]

    static func parse(_ d: [String: Any]) -> MessageReactions? {
        let emoji = (d["reactions"] as? [String] ?? []).filter { !$0.isEmpty }
        guard !emoji.isEmpty else { return nil }
        return MessageReactions(emoji: emoji, count: max((d["reactionCount"] as? NSNumber)?.intValue ?? 0, emoji.count))
    }

    /// "👍❤️ 5"; the number only when the emoji don't already say it.
    var label: String { emoji.joined() + (count > emoji.count ? " \(count)" : "") }
}
