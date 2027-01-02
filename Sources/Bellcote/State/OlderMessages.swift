import CoreGraphics
import Foundation

enum OlderLoadResult: Equatable {
    case added(Int)
    case reachedStart(phoneOnly: Bool)
    /// The list holds as many rows as Bellcote keeps for a chat.
    case limit
    case chatChanged
    case failed

    init(_ value: Any?) {
        guard let dict = value as? [String: Any], let status = dict["status"] as? String else {
            self = .failed
            return
        }
        switch status {
        case "ok": self = .added((dict["added"] as? NSNumber)?.intValue ?? 0)
        case "start": self = .reachedStart(phoneOnly: dict["phoneOnly"] as? Bool ?? false)
        case "limit": self = .limit
        case "chat-changed": self = .chatChanged
        default: self = .failed
        }
    }
}

struct OlderMessages: Equatable {
    enum Phase: Equatable {
        case idle
        case loading
        case reachedStart(phoneOnly: Bool)
        /// No more loads for this chat, not even a retry: the bridge would return the same answer.
        case limit
    }

    private(set) var chat: String?
    private(set) var phase: Phase = .idle
    /// Auto-loading fires once per scroll gesture: pulls during a load, or the same gesture
    /// continuing after it, used to chain loads.
    private(set) var armed = false

    mutating func show(_ chat: String?) {
        guard chat != self.chat else { return }
        self.chat = chat
        phase = .idle
        armed = false
    }

    /// A new scroll gesture.
    mutating func gestureBegan() {
        armed = phase != .loading
    }

    mutating func beginAuto(for chat: String?) -> Bool {
        guard armed, chat == self.chat || self.chat == nil else { return false }
        armed = false
        return begin(for: chat)
    }

    /// Auto-loading stops at the start, but `retry` still works: "reached start" can be wrong on a slow network.
    mutating func begin(for chat: String?, retry: Bool = false) -> Bool {
        show(chat)
        guard chat != nil else { return false }
        switch phase {
        case .idle: break
        case .reachedStart: guard retry else { return false }
        case .loading, .limit: return false
        }
        phase = .loading
        return true
    }

    mutating func finish(_ result: OlderLoadResult, for chat: String?) {
        guard chat == self.chat, phase == .loading else { return }
        switch result {
        case .reachedStart(let phoneOnly): phase = .reachedStart(phoneOnly: phoneOnly)
        case .limit: phase = .limit
        case .added, .chatChanged, .failed: phase = .idle
        }
    }

    /// Requires a user scroll so the initial layout, which also starts at the top, doesn't trigger a load.
    /// Content that fits has no scrolling; the button at the top covers that case.
    static func shouldAutoLoad(userScrolled: Bool, offsetY: CGFloat,
                               contentHeight: CGFloat, containerHeight: CGFloat) -> Bool {
        userScrolled && offsetY <= containerHeight * leadScreens && contentHeight > containerHeight + 1
    }

    /// Older rows are loaded this many screens before the user reaches the top.
    static let leadScreens: CGFloat = 2
}

/// Compares message rows only: date dividers are keyed by their text ("Today"), so a load of the same day
/// keeps the same first divider and two chats can share one.
enum MessageListChange {
    static func messageIDs(_ rows: [ChatMessage]) -> [String] {
        rows.filter { !$0.system }.map(\.id)
    }

    /// Another chat's rows (no message in common).
    static func isReplacement(old: [String], new: [String]) -> Bool {
        !old.isEmpty && !new.isEmpty && Set(old).isDisjoint(with: new)
    }

    /// Rows were added above the previous first row (older messages loaded).
    static func isFrontInsert(old: [String], new: [String]) -> Bool {
        guard let first = old.first, new.first != first, let index = new.firstIndex(of: first) else { return false }
        return index > 0
    }

    /// More rows are above the row at `index` of `old` than before, wherever they went in.
    static func addsAbove(_ index: Int, old: [String], new: [String]) -> Bool {
        guard old.indices.contains(index), let now = new.firstIndex(of: old[index]) else { return false }
        return now > index
    }

    /// A row was added below the previous last row. When WhatsApp drops the newest rows from its page
    /// the last row changes too, and that must not scroll to the bottom.
    static func isAppend(old: [String], new: [String]) -> Bool {
        guard let last = old.last else { return !new.isEmpty }
        guard new.last != last, let index = new.firstIndex(of: last) else { return false }
        return index < new.count - 1
    }
}
