import Foundation

/// Why nobody can see the screen right now.
enum AwaySignal: CaseIterable {
    case displayAsleep
    case sessionInactive
    case locked
}

/// Decides when the hidden WhatsApp Web page is torn down and when it is rebuilt. The page costs
/// 0.75–1.25 GB (physical footprint, macOS 26.7) and a steady trickle of CPU even when idle.
/// WebKit and `PageTrimPolicy` take some of that back while it runs, but most of it is the page's live data, so the
/// page is closed while nobody can see the screen: display asleep, another user's session in front, or
/// the screen locked. Locking always counts: banners are opt-in and the menu bar is Bellcote's main
/// signal, which nobody sees on a locked screen. Mouse and keyboard idle time never count.
struct PagePausePolicy {
    /// A lock or display sleep this short is ignored, so a quick glance away doesn't reload the page.
    static let grace: TimeInterval = 60

    private var signals: Set<AwaySignal> = []
    /// When the first away signal turned on; nil while the user can see the screen.
    private(set) var awaySince: Date?
    private(set) var isPaused = false

    var isAway: Bool { !signals.isEmpty }

    mutating func set(_ signal: AwaySignal, _ on: Bool, now: Date) {
        if on { signals.insert(signal) } else { signals.remove(signal) }
        if signals.isEmpty {
            awaySince = nil
        } else if awaySince == nil {
            awaySince = now
        }
    }

    /// Between `systemWillSleep` and `systemDidWake`; nothing pauses then.
    private(set) var isSystemAsleep = false

    /// Wake notifications can arrive after an overdue timer or a display-wake signal, so the policy
    /// refuses to pause from the moment the Mac starts sleeping until it says it woke.
    mutating func systemWillSleep() { isSystemAsleep = true }

    /// The Mac slept: the page cost nothing meanwhile, so the grace period starts again from the wake.
    /// Otherwise every lid open would tear the page down at the lock screen, seconds before Touch ID.
    mutating func systemDidWake(now: Date) {
        isSystemAsleep = false
        if isAway { awaySince = now }
    }

    /// The user is plainly at the Mac (the popover opened): clears every signal, so a missed unlock or
    /// wake notification can't keep the page paused while they work.
    mutating func userIsPresent() {
        signals.removeAll()
        awaySince = nil
    }

    /// Never while signed out (QR, startup) or while something is being sent, downloaded or logged out.
    func shouldPause(now: Date, enabled: Bool, loggedIn: Bool, busy: Bool) -> Bool {
        guard enabled, loggedIn, !busy, !isPaused, !isSystemAsleep, let awaySince else { return false }
        return now.timeIntervalSince(awaySince) >= Self.grace
    }

    /// Back as soon as every signal is clear, or right away when the setting is turned off.
    func shouldResume(enabled: Bool) -> Bool {
        isPaused && (!isAway || !enabled)
    }

    mutating func didPause() { isPaused = true }
    mutating func didResume() { isPaused = false }
}
