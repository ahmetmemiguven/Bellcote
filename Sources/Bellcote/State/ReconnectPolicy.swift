import Foundation

/// After the Mac wakes or the network comes back, retries a WhatsApp Web load that failed or stalled
/// while offline, so the user doesn't have to press Retry. A loaded page is left alone: WhatsApp Web
/// reconnects its own socket.
struct ReconnectPolicy {
    /// Wake and "network is back" usually arrive together; reload once for both.
    static let minInterval: TimeInterval = 10

    private(set) var lastReload: Date?

    mutating func shouldReload(hasChats: Bool, showsQR: Bool, stalled: Bool, now: Date) -> Bool {
        guard !hasChats, !showsQR, stalled else { return false }
        if let lastReload, now.timeIntervalSince(lastReload) < Self.minInterval { return false }
        lastReload = now
        return true
    }
}
