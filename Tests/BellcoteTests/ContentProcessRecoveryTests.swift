import Foundation
import Testing
@testable import Bellcote

struct ContentProcessRecoveryTests {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    /// Runs the crashes in order; `#expect` can't call a mutating method itself.
    private func answers(_ r: inout ContentProcessRecovery, at times: [Date]) -> [Bool] {
        times.map { r.shouldReload(at: $0) }
    }

    @Test func reloadsUpToTheLimitWithinAMinute() {
        var r = ContentProcessRecovery()
        let got = answers(&r, at: [t0, t0 + 5, t0 + 10, t0 + 15, t0 + 30])
        #expect(got == [true, true, true, false, false])
    }

    @Test func oldCrashesStopCounting() {
        var r = ContentProcessRecovery()
        let got = answers(&r, at: [t0, t0 + 1, t0 + 2, t0 + 20, t0 + ContentProcessRecovery.window + 1])
        #expect(got == [true, true, true, false, true])
    }

    @Test func occasionalCrashesAlwaysReload() {
        var r = ContentProcessRecovery()
        let got = answers(&r, at: (0..<10).map { t0 + Double($0) * 3600 })
        #expect(got == Array(repeating: true, count: 10))
        #expect(r.recent.count == 1)
    }
}
