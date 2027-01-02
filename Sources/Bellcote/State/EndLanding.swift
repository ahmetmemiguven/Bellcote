import CoreGraphics
import QuartzCore

/// Brings a newly opened chat to its newest message and keeps it there until the user scrolls.
/// A scroll asked for together with the new rows resolves against the layout before them, so a long chat
/// opened after a short one stopped near its oldest message. This checks where the list really is after
/// each layout and asks again, a few times at most.
struct EndLanding: Equatable {
    struct Metrics: Equatable {
        var height: CGFloat
        var openHeight: CGFloat
        /// A banner's room at the top arrives one update after the height it takes, with the same distance to the
        /// end, and undoes the scroll made in between.
        var topInset: CGFloat = 0
        var distanceToEnd: CGFloat

        /// How far the list must move to stay at its end while only the room for it changes: the reply bar or a card
        /// coming or going, the compose box growing. nil for any other change.
        func followShift(from old: Metrics) -> CGFloat? {
            guard openHeight != old.openHeight, height == old.height, topInset == old.topInset,
                  height > openHeight, abs(old.distanceToEnd) <= EndLanding.tolerance else { return nil }
            return distanceToEnd - old.distanceToEnd
        }
    }

    /// The list's own bottom padding stays below the newest message.
    static let tolerance: CGFloat = 16
    static let maxTries = 4
    /// A move this long after the last resize is the user's.
    static let settleTime: CFTimeInterval = 0.5

    private(set) var active = true
    private var tries = 0
    private var resizedAt: CFTimeInterval = 0

    mutating func begin() { self = EndLanding() }
    mutating func stop() { active = false }

    /// Whether the list must scroll to the end after this layout or scroll change.
    mutating func needsScroll(old: Metrics, new: Metrics, now: CFTimeInterval = CACurrentMediaTime()) -> Bool {
        guard active else { return false }
        if new.height != old.height || new.openHeight != old.openHeight || new.topInset != old.topInset {
            tries = Self.maxTries
            resizedAt = now
        }
        // Past the end: a banner that left still holds its room until the next scroll.
        let past = new.distanceToEnd < -1 && new.height > new.openHeight
        // The tries stay: a scroll asked for just before can still land short after this.
        guard new.distanceToEnd > Self.tolerance || past else { return false }
        // Away from the end with nothing resized: the user moved it (the scroll bar has no scroll phase).
        guard tries > 0, now - resizedAt < Self.settleTime else {
            active = false
            return false
        }
        tries -= 1
        return true
    }
}
