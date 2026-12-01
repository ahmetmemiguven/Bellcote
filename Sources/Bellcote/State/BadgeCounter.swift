import Foundation

/// Like an iOS badge: resets when the popover opens. While it's open, only other chats than the one
/// on screen count, so a message elsewhere still shows in the menu bar. The page title counts unread *chats*, and
/// WhatsApp Web posts one notification for consecutive messages from a chat, so messages are also
/// counted from per-chat unread increases. The badge is the largest of the title delta, the
/// notification count and those increases.
struct BadgeCounter: Equatable {
    private(set) var total = 0
    private var baseline = 0
    private var notified = 0
    private var newPerChat: [String: Int] = [:]
    private var lastUnread: [String: Int] = [:]
    /// After the popover closes during search, lists are only recorded for a few seconds, so changes that
    /// arrived while the list was frozen don't count as new. Timed, because no new list arrives until it changes.
    private var recordUntil: Date?
    private var lastListKeys: Set<String> = []

    private var chatIncrease: Int { newPerChat.values.reduce(0, +) }

    var displayed: Int { max(0, total - baseline, notified, chatIncrease) }

    /// What the menu bar shows: nothing while the access policy holds alerts back. The counts keep
    /// running underneath, so the real number is back as soon as alerts are.
    func displayed(deliversAlerts: Bool) -> Int { deliversAlerts ? displayed : 0 }

    mutating func noteIncoming(popoverOpen: Bool) {
        if !popoverOpen { notified += 1 }
    }

    /// A decrease (read on another device) drops that chat's new count too. A chat seen for the first
    /// time is only recorded; the title delta covers it. Returns the chats whose new messages were counted.
    /// With the popover open, a nil `openChat` counts nothing; pass "" when no chat is on screen.
    @discardableResult
    mutating func update(chatUnread: [String: Int], popoverOpen: Bool, openChat: String? = nil,
                         now: Date = Date()) -> [String] {
        let recordOnly = recordUntil.map { now < $0 } ?? false
        var risen: [String] = []
        lastListKeys = Set(chatUnread.keys)
        for (key, unread) in chatUnread {
            if let prev = lastUnread[key] {
                let counts = !recordOnly && !(popoverOpen && (openChat == nil || key == openChat))
                if counts, unread > prev {
                    newPerChat[key, default: 0] += unread - prev
                    risen.append(key)
                }
                if let n = newPerChat[key], n > unread { newPerChat[key] = unread == 0 ? nil : unread }
            }
            lastUnread[key] = unread
        }
        return risen.sorted()
    }

    mutating func update(total: Int, popoverOpen: Bool) {
        let dropped = total < self.total
        self.total = total
        if popoverOpen || total < baseline { baseline = total }
        // Read on another device: the coarse notification count can't be trusted. Per-chat counts drop
        // when their own chats are read.
        if popoverOpen || dropped { notified = 0 }
        if total == 0 { newPerChat = [:] }
        if dropped { newPerChat = newPerChat.filter { lastListKeys.contains($0.key) } }
    }

    mutating func acknowledge() { baseline = total; notified = 0; newPerChat = [:] }

    mutating func popoverClosedDuringSearch(now: Date = Date()) { recordUntil = now.addingTimeInterval(3) }
}
