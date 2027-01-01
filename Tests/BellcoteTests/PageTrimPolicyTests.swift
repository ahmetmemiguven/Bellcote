import Foundation
import Testing
@testable import Bellcote

struct PageTrimPolicyTests {
    private let t0 = Date(timeIntervalSince1970: 1_000)
    private let delay = PageTrimPolicy.delay
    private let interval = PageTrimPolicy.interval

    @Test func trimsAfterThePopoverClosesAndThenRepeats() {
        var p = PageTrimPolicy()
        #expect(p.nextCheck(now: t0) == nil)
        p.setIdle(true, now: t0)
        #expect(p.nextCheck(now: t0) == t0 + delay)
        #expect(!p.shouldTrim(now: t0 + delay - 1, busy: false))
        #expect(p.shouldTrim(now: t0 + delay, busy: false))
        p.didTrim(now: t0 + delay)
        #expect(!p.shouldTrim(now: t0 + delay + 1, busy: false))
        #expect(p.nextCheck(now: t0 + delay) == t0 + delay + interval)
    }

    /// Before WebKit lets go of a page that was just visible, a trim would free nothing.
    @Test func waitsLongerThanWebKitHoldsThePage() {
        #expect(delay > 8 * 60)
    }

    @Test func reopeningStartsTheWaitAgain() {
        var p = PageTrimPolicy()
        p.setIdle(true, now: t0)
        p.setIdle(false, now: t0 + 30)
        #expect(p.nextCheck(now: t0 + 30) == nil)
        #expect(!p.shouldTrim(now: t0 + delay, busy: false))
        p.setIdle(true, now: t0 + 40)
        #expect(p.nextCheck(now: t0 + 40) == t0 + 40 + delay)
    }

    /// Someone who opens the popover more often than `interval` still gets a trim.
    @Test func oftenOpenedPopoverIsStillTrimmed() {
        var p = PageTrimPolicy()
        p.setIdle(true, now: t0)
        p.didTrim(now: t0 + delay)
        let reopened = t0 + delay + interval - 60
        p.setIdle(false, now: reopened)
        p.setIdle(true, now: reopened + 10)
        #expect(p.nextCheck(now: reopened + 10) == reopened + 10 + delay)
    }

    @Test func aRepeatedIdleSignalKeepsTheStart() {
        var p = PageTrimPolicy()
        p.setIdle(true, now: t0)
        p.setIdle(true, now: t0 + 50)
        #expect(p.shouldTrim(now: t0 + delay, busy: false))
    }

    @Test func waitsForWorkInFlight() {
        var p = PageTrimPolicy()
        p.setIdle(true, now: t0)
        let due = t0 + delay
        #expect(!p.shouldTrim(now: due, busy: true))
        #expect(p.nextCheck(now: due) == due + PageTrimPolicy.busyRetry)
        #expect(p.shouldTrim(now: due + PageTrimPolicy.busyRetry, busy: false))
    }

    @Test func aNewPageIsTrimmedOnItsOwnSchedule() {
        var p = PageTrimPolicy()
        p.setIdle(true, now: t0)
        p.didTrim(now: t0 + delay)
        p.pageReplaced()
        p.setIdle(true, now: t0 + delay + 60)
        #expect(p.nextCheck(now: t0 + delay + 60) == t0 + 2 * delay + 60)
    }
}
