import Foundation

enum HapticSchedule {
    /// So a burst of messages doesn't turn into a burst of taps.
    static let cooldown: TimeInterval = 1.0

    /// Seconds after the first tap.
    static func offsets(for pattern: HapticPattern) -> [TimeInterval] {
        switch pattern {
        case .off: return []
        case .single: return [0]
        case .double: return [0, 0.12]
        case .triple: return [0, 0.12, 0.24]
        case .long: return (0..<6).map { Double($0) * 0.08 }
        }
    }

    static func shouldPlay(pattern: HapticPattern, onlyWhenClosed: Bool, popoverOpen: Bool,
                           now: Date, lastPlayed: Date?) -> Bool {
        guard pattern != .off else { return false }
        if onlyWhenClosed && popoverOpen { return false }
        guard let lastPlayed, now >= lastPlayed else { return true } // clock moved back: don't stay locked out
        return now.timeIntervalSince(lastPlayed) >= cooldown
    }

    /// True when the open chat's message list gained a new incoming message at the bottom.
    /// While the popover is open WhatsApp Web posts no notification, so this is how a haptic notices one.
    static func gainedIncoming(previous: [ChatMessage], current: [ChatMessage]) -> Bool {
        guard !previous.isEmpty, let last = current.last, !last.outgoing, !last.system,
              last.id != previous.last?.id else { return false }
        return !previous.contains { $0.id == last.id }
    }
}
