import Foundation

/// Reloads WhatsApp Web after WebKit's content process dies (memory pressure, a WebKit crash), so a
/// menu bar app that stays open for days does not sit on a blank page. A page that keeps crashing
/// stops being reloaded and shows the normal "couldn't load" state with its Retry button.
struct ContentProcessRecovery {
    static let window: TimeInterval = 60
    static let maxReloads = 3

    private(set) var recent: [Date] = []

    /// Records a crash at `now` and says whether to reload automatically.
    mutating func shouldReload(at now: Date) -> Bool {
        recent.removeAll { now.timeIntervalSince($0) >= Self.window }
        guard recent.count < Self.maxReloads else { return false }
        recent.append(now)
        return true
    }
}
