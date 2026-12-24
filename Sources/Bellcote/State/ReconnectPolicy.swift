import Foundation

/// Retries a WhatsApp Web load that failed or stalled, so the user doesn't have to press Retry: at once when
/// the Mac wakes or the network comes back, and with growing pauses while the network is only slow. A loaded
/// page is left alone: WhatsApp Web reconnects its own socket.
struct ReconnectPolicy {
    /// Wake and "network is back" usually arrive together; reload once for both.
    static let minInterval: TimeInterval = 10

    /// How long a load stays stalled before the first, second… automatic retry; the last one repeats.
    static let retryDelays: [TimeInterval] = [10, 30, 60, 120, 300]

    private(set) var lastReload: Date?
    private(set) var retries = 0
    private var stalledSince: Date?

    mutating func shouldReload(hasChats: Bool, showsQR: Bool, stalled: Bool, now: Date) -> Bool {
        guard !hasChats, !showsQR, stalled else { return false }
        if let lastReload, now.timeIntervalSince(lastReload) < Self.minInterval { return false }
        lastReload = now
        stalledSince = nil
        return true
    }

    /// Asked every few seconds while no page is up. `stalled` is false for a load that may not be interrupted.
    mutating func shouldRetry(stalled: Bool, online: Bool, now: Date) -> Bool {
        // Offline a retry can't work; `shouldReload` acts when the network comes back.
        guard stalled, online else { stalledSince = nil; return false }
        guard let since = stalledSince else { stalledSince = now; return false }
        let delay = Self.retryDelays[min(retries, Self.retryDelays.count - 1)]
        guard now.timeIntervalSince(since) >= delay else { return false }
        retries += 1
        lastReload = now
        stalledSince = nil
        return true
    }

    /// The chat list or the QR code showed: the next problem starts with the short pause again.
    mutating func pageCameUp() {
        retries = 0
        stalledSince = nil
    }
}
