import Foundation

/// Someone is typing or recording a voice message in a chat.
struct TypingStatus: Equatable {
    enum Kind: String { case typing, recording }

    let kind: Kind
    /// The sender in a group; empty in a one-to-one chat.
    var who = ""

    var label: String {
        switch (kind, who.isEmpty) {
        case (.typing, true):
            String(localized: "typing…", comment: "Shown while the other person types.")
        case (.typing, false):
            String(localized: "\(who): typing…", comment: "Shown while someone types in a group; the argument is their name, or several people.")
        case (.recording, true):
            String(localized: "recording audio…", comment: "Shown while the other person records a voice message.")
        case (.recording, false):
            String(localized: "\(who): recording audio…", comment: "Shown while someone records a voice message in a group; the argument is their name, or several people.")
        }
    }

    /// The bridge's "typing" message, by chat key (`ChatSummary.key`).
    static func parse(_ dict: [String: Any]) -> [String: TypingStatus] {
        var result: [String: TypingStatus] = [:]
        for entry in dict["chats"] as? [[String: Any]] ?? [] {
            guard let key = entry["key"] as? String, !key.isEmpty,
                  let kind = (entry["kind"] as? String).flatMap(Kind.init(rawValue:)) else { continue }
            result[key] = TypingStatus(kind: kind, who: entry["who"] as? String ?? "")
        }
        return result
    }
}
