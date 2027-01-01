import Foundation

/// Sent by the page every 3 s (the "health" message in Bridge.swift).
struct HealthReport: Equatable {
    var loggedIn: Bool
    var chatOpen: Bool
    var chat: String
    var chatList: Bool
    /// Every chat archived (or none yet): no rows, which isn't a changed page.
    var listEmpty: Bool
    var messageList: Bool
    var composer: Bool

    init(loggedIn: Bool, chatOpen: Bool, chat: String = "",
         chatList: Bool, listEmpty: Bool = false, messageList: Bool, composer: Bool) {
        self.loggedIn = loggedIn
        self.chatOpen = chatOpen
        self.chat = chat
        self.chatList = chatList
        self.listEmpty = listEmpty
        self.messageList = messageList
        self.composer = composer
    }

    init?(_ dict: [String: Any]) {
        guard dict["type"] as? String == "health",
              let loggedIn = dict["loggedIn"] as? Bool,
              let chatList = dict["chatList"] as? Bool,
              let messageList = dict["messageList"] as? Bool,
              let composer = dict["composer"] as? Bool else { return nil }
        self.init(loggedIn: loggedIn,
                  chatOpen: dict["chatOpen"] as? Bool ?? false,
                  chat: dict["chat"] as? String ?? "",
                  chatList: chatList, listEmpty: dict["listEmpty"] as? Bool ?? false,
                  messageList: messageList, composer: composer)
    }
}

/// Decides when "WhatsApp Web changed". Nothing counts while logged out. A part is broken after
/// `threshold` misses in a row; one hit clears it. Messages and the compose box count only with a
/// chat open, and only after missing in `chatsNeeded` different chats, `perChatMisses` times each:
/// admin-only groups and channels genuinely have no compose box, so one chat isn't enough.
struct SelectorHealth: Equatable {
    enum Part: String, CaseIterable {
        case chatList, messageList, composer

        var displayName: String {
            switch self {
            case .chatList: return String(localized: "chat list", comment: "A part of WhatsApp Web that Bellcote can't find.")
            case .messageList: return String(localized: "messages", comment: "A part of WhatsApp Web that Bellcote can't find.")
            case .composer: return String(localized: "message box", comment: "A part of WhatsApp Web that Bellcote can't find.")
            }
        }

        var needsOpenChat: Bool { self != .chatList }
    }

    /// Polls in a row (every 3 s, so about 12 s).
    static let threshold = 4
    static let chatsNeeded = 2
    static let perChatMisses = 2

    private(set) var misses: [Part: Int] = [:]
    private(set) var missedChats: [Part: [String: Int]] = [:]

    var brokenParts: [Part] {
        Part.allCases.filter { part in
            guard (misses[part] ?? 0) >= Self.threshold else { return false }
            guard part.needsOpenChat else { return true }
            let chats = (missedChats[part] ?? [:]).values.filter { $0 >= Self.perChatMisses }
            return chats.count >= Self.chatsNeeded
        }
    }

    var isBroken: Bool { !brokenParts.isEmpty }

    mutating func record(_ report: HealthReport) {
        guard report.loggedIn else { reset(); return }
        update(.chatList, found: report.chatList || report.listEmpty, chat: "")
        guard report.chatOpen else { return }
        update(.messageList, found: report.messageList, chat: report.chat)
        update(.composer, found: report.composer, chat: report.chat)
    }

    mutating func reset() {
        misses = [:]
        missedChats = [:]
    }

    private mutating func update(_ part: Part, found: Bool, chat: String) {
        if found {
            misses[part] = nil
            missedChats[part] = nil
        } else {
            misses[part, default: 0] += 1
            missedChats[part, default: [:]][chat, default: 0] += 1
        }
    }

    // MARK: Issue reporting

    static let issuesURL = URL(string: "https://github.com/ahmetmemiguven/Bellcote/issues")!

    /// Holds only the missing parts' names and versions; no chat names, messages or contacts.
    /// Opens in the browser only when the user clicks.
    /// A build with its own support page opens that page instead (no prefilled report).
    static func issueURL(parts: [Part], appVersion: String, osVersion: String,
                         supportPage: URL? = SupportLinks.hosted?.support) -> URL {
        if let supportPage { return supportPage }
        let names = parts.map(\.rawValue).joined(separator: ", ")
        let title = "WhatsApp Web changed: \(names.isEmpty ? "unknown part" : names) not found"
        let body = """
        Bellcote couldn't find these parts: \(names.isEmpty ? "-" : names)

        Bellcote: \(appVersion)
        macOS: \(osVersion)

        What's happening (optional):
        """
        var c = URLComponents(url: issuesURL.appendingPathComponent("new"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "title", value: title), URLQueryItem(name: "body", value: body)]
        return c.url ?? issuesURL
    }
}
