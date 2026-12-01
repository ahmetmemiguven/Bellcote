import Foundation

/// While a paused page is rebuilt, WhatsApp Web passes through a blank title, "not logged in" and an
/// empty chat list, and it loads the messages that arrived meanwhile as history. The gate hides that dip,
/// so the menu bar keeps its last count and missed messages update it silently, without alerts. It opens
/// once the chat list is back, when the QR shows (the session was lost while paused), or after `timeout`
/// so a page stuck elsewhere ("Use here", no chats, a stall) can't silence alerts for good.
struct ResumeGate {
    enum Event: Equatable {
        /// The unread count read from the page title.
        case unreadTitle(Int)
        /// The bridge's "login" message.
        case login(loggedIn: Bool, qr: Bool)
        /// The bridge's "state" message. Logged in can come before any chat rows exist.
        case state(loggedIn: Bool, chatCount: Int)
        /// The bridge's "notify" message.
        case notify
    }

    /// A resumed page normally has its chat list in about 20 s (measured 2026-11-29).
    static let timeout: TimeInterval = 90

    private(set) var isClosed = false
    private var closedAt: Date?
    /// True right after the `admit` that opened the gate: the title count dropped meanwhile is replayed then.
    private(set) var openedOnLastAdmit = false

    mutating func close(at now: Date) {
        isClosed = true
        closedAt = now
    }

    /// Whether WebController should handle the event.
    mutating func admit(_ event: Event) -> Bool {
        openedOnLastAdmit = false
        guard isClosed else { return true }
        switch event {
        case .unreadTitle, .notify:
            return false
        case .login(_, qr: true):
            open()
            return true
        case .login(let loggedIn, qr: false):
            return loggedIn
        case .state(let loggedIn, let chatCount):
            guard loggedIn, chatCount > 0 else { return false }
            open()
            return true
        }
    }

    /// Opens the gate once `timeout` has passed; true when this call opened it.
    mutating func expire(now: Date) -> Bool {
        // A clock set back (now before closedAt) counts as expired rather than silencing alerts longer.
        guard isClosed, let closedAt,
              now < closedAt || now.timeIntervalSince(closedAt) >= Self.timeout else { return false }
        open()
        return true
    }

    private mutating func open() {
        isClosed = false
        closedAt = nil
        openedOnLastAdmit = true
    }
}
