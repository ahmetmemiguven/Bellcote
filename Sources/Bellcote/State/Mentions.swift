import Foundation

/// @mentions in group chats. The composer is plain text: a picked name is written as "@Name" and
/// remembered, and at send time the bridge turns each remembered "@Name" into a real WhatsApp mention
/// by picking it from WhatsApp Web's own @ list (see `insertText` in Bridge.swift).
enum Mentions {
    /// Only group chats have members to mention. Keys are WhatsApp Web chat IDs (…@g.us for groups).
    static func isGroup(_ key: String?) -> Bool {
        key?.hasSuffix("@g.us") == true
    }

    /// The "@query" being typed at the end of the draft, if any. The query is one word: WhatsApp Web
    /// closes its own @ list at a space (live 2026-11), so the bridge can only search by a single word.
    static func activeQuery(in text: String) -> (range: Range<String.Index>, query: String)? {
        guard let at = text.lastIndex(of: "@") else { return nil }
        let query = text[text.index(after: at)...]
        guard !query.contains(where: { $0.isWhitespace || $0 == "@" }) else { return nil }
        // "mail@example" is an address, not a mention.
        if at > text.startIndex, !text[text.index(before: at)].isWhitespace { return nil }
        return (at..<text.endIndex, String(query))
    }

    /// The draft with the "@query" at its end replaced by "@Name ".
    static func complete(_ text: String, with name: String) -> String {
        guard let active = activeQuery(in: text) else { return text }
        return text.replacingCharacters(in: active.range, with: "@\(name) ")
    }

    /// The picked names still written in full in `text`, longest first so "@Ali Veli" wins over "@Ali".
    static func present(_ picked: [String], in text: String) -> [String] {
        Array(Set(picked.filter { !$0.isEmpty && isWritten($0, in: text) }))
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
    }

    /// "@Name" followed by the end or a non-letter, non-digit: "@Ali" isn't written in "@Alibaba".
    /// Bridge.swift's `mentionAt` uses the same rule.
    static func isWritten(_ name: String, in text: String) -> Bool {
        let text = text.precomposedStringWithCanonicalMapping
        let name = name.precomposedStringWithCanonicalMapping
        var rest = text[...]
        while let r = rest.range(of: "@\(name)", options: .literal) {
            let after = rest[r.upperBound...].first
            if after.map({ !($0.isLetter || $0.isNumber) }) ?? true { return true }
            rest = rest[rest.index(after: r.lowerBound)...]
        }
        return false
    }

    /// Case- and accent-insensitive, Turkish-aware ("ayse" finds "Ayşe", "isik" finds "Işık"):
    /// true when any word of `name` starts with `query`, or the whole name does.
    static func matches(_ name: String, query: String) -> Bool {
        let q = fold(query)
        guard !q.isEmpty else { return true }
        let n = fold(name)
        return n.hasPrefix(q) || n.split(separator: " ").contains { $0.hasPrefix(q) }
    }

    static func fold(_ s: String) -> String {
        // Dotless i and capital dotted I have no accent to fold away.
        s.replacingOccurrences(of: "\u{0131}", with: "i")
            .replacingOccurrences(of: "\u{0130}", with: "i")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
            .trimmingCharacters(in: .whitespaces)
    }
}
