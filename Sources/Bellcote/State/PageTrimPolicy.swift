import Foundation

/// Decides when WebKit is made to free what the hidden page can rebuild while it keeps running (garbage,
/// compiled scripts, caches). WebKit does it by itself only once, 8 minutes after the page first goes off
/// screen; opening and closing the popover doesn't bring that back. Each time takes about a second of CPU.
struct PageTrimPolicy {
    /// After the popover closes. WebKit holds a page that was just visible for 8 minutes and frees nothing
    /// before that, so this must stay longer.
    static let delay: TimeInterval = 10 * 60
    /// Between two trims; the page fills up again only slowly.
    static let interval: TimeInterval = 30 * 60
    /// How soon to look again when something is being sent, downloaded or recorded.
    static let busyRetry: TimeInterval = 30

    /// When the popover closed or the page came up behind it; nil while there is nothing to trim.
    private var idleSince: Date?
    private var lastTrim: Date?

    mutating func setIdle(_ idle: Bool, now: Date) {
        if !idle { idleSince = nil } else if idleSince == nil { idleSince = now }
    }

    mutating func didTrim(now: Date) { lastTrim = now }

    /// A new page fills up on its own, whenever the old one was trimmed.
    mutating func pageReplaced() { self = PageTrimPolicy() }

    func shouldTrim(now: Date, busy: Bool) -> Bool {
        guard !busy, let due else { return false }
        return now >= due
    }

    /// When to ask `shouldTrim` again; nil while the popover is open or there is no page.
    func nextCheck(now: Date) -> Date? {
        guard let due else { return nil }
        return due > now ? due : now.addingTimeInterval(Self.busyRetry)
    }

    private var due: Date? {
        guard let idleSince else { return nil }
        let first = idleSince.addingTimeInterval(Self.delay)
        guard let lastTrim else { return first }
        return max(first, lastTrim.addingTimeInterval(Self.interval))
    }
}
