import Foundation
import Testing
@testable import Bellcote

struct PagePausePolicyTests {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    private func check(_ p: PagePausePolicy, at now: Date, enabled: Bool = true,
                       loggedIn: Bool = true, busy: Bool = false) -> Bool {
        p.shouldPause(now: now, enabled: enabled, loggedIn: loggedIn, busy: busy)
    }

    @Test func pausesAfterGrace() {
        var p = PagePausePolicy()
        p.set(.locked, true, now: t0)
        #expect(!check(p, at: t0 + 59))
        #expect(check(p, at: t0 + 60))
    }

    @Test func shortAbsenceDoesNothing() {
        var p = PagePausePolicy()
        p.set(.locked, true, now: t0)
        p.set(.locked, false, now: t0 + 30)
        #expect(!p.isAway)
        #expect(p.awaySince == nil)
        #expect(!check(p, at: t0 + 90))
    }

    @Test func secondSignalKeepsTheStart() {
        var p = PagePausePolicy()
        p.set(.locked, true, now: t0)
        p.set(.displayAsleep, true, now: t0 + 50)
        #expect(check(p, at: t0 + 60))
    }

    @Test func resumeNeedsEverySignalClear() {
        var p = PagePausePolicy()
        p.set(.locked, true, now: t0)
        p.set(.displayAsleep, true, now: t0)
        p.didPause()
        p.set(.displayAsleep, false, now: t0 + 100)
        #expect(!p.shouldResume(enabled: true))
        p.set(.locked, false, now: t0 + 110)
        #expect(p.shouldResume(enabled: true))
    }

    @Test func neverPausesWhenSignedOutDisabledOrBusy() {
        var p = PagePausePolicy()
        p.set(.sessionInactive, true, now: t0)
        #expect(!check(p, at: t0 + 60, loggedIn: false))
        #expect(!check(p, at: t0 + 60, enabled: false))
        #expect(!check(p, at: t0 + 60, busy: true))
    }

    @Test func busyOnlyDefers() {
        var p = PagePausePolicy()
        p.set(.locked, true, now: t0)
        #expect(!check(p, at: t0 + 60, busy: true))
        #expect(check(p, at: t0 + 70, busy: false))
    }

    @Test func turningTheSettingOffResumes() {
        var p = PagePausePolicy()
        p.set(.locked, true, now: t0)
        p.didPause()
        #expect(!p.shouldResume(enabled: true))
        #expect(p.shouldResume(enabled: false))
    }

    @Test func noDoublePause() {
        var p = PagePausePolicy()
        p.set(.locked, true, now: t0)
        p.didPause()
        #expect(!check(p, at: t0 + 120))
        p.didResume()
        #expect(!p.isPaused)
    }

    // Lid closed: lock and display sleep fire, then the Mac sleeps for hours. Waking must not count
    // the sleep as away time, or every lid open would tear the page down at the lock screen.
    @Test func systemSleepDoesNotCountAsAwayTime() {
        var p = PagePausePolicy()
        p.set(.locked, true, now: t0)
        p.set(.displayAsleep, true, now: t0 + 1)
        p.systemDidWake(now: t0 + 3_600)
        #expect(!check(p, at: t0 + 3_610))
        #expect(check(p, at: t0 + 3_660))
    }

    // Between willSleep and didWake nothing pauses, even a signal or an overdue timer that slips in;
    // the grace period starts again from the wake.
    @Test func nothingPausesBetweenSleepAndWake() {
        var p = PagePausePolicy()
        p.set(.locked, true, now: t0)
        p.systemWillSleep()
        p.set(.displayAsleep, true, now: t0 + 2)
        #expect(!check(p, at: t0 + 3_600))
        #expect(p.isSystemAsleep)
        p.systemDidWake(now: t0 + 3_600)
        #expect(!p.isSystemAsleep)
        #expect(!check(p, at: t0 + 3_610))
        #expect(check(p, at: t0 + 3_660))
    }

    @Test func wakeWhilePresentChangesNothing() {
        var p = PagePausePolicy()
        p.systemDidWake(now: t0)
        #expect(p.awaySince == nil)
    }

    // A missed unlock or wake notification must not leave the page paused while the user works.
    @Test func userPresenceClearsEverySignal() {
        var p = PagePausePolicy()
        p.set(.locked, true, now: t0)
        p.set(.sessionInactive, true, now: t0)
        p.didPause()
        p.userIsPresent()
        #expect(!p.isAway)
        #expect(p.awaySince == nil)
        #expect(p.shouldResume(enabled: true))
    }
}
