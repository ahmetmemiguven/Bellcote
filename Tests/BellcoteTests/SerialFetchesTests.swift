import Foundation
import Testing
@testable import Bellcote

@MainActor
struct SerialFetchesTests {
    @MainActor final class Gate {
        private var waiters: [CheckedContinuation<Void, Never>] = []
        private var open = false
        func wait() async {
            if open { return }
            await withCheckedContinuation { waiters.append($0) }
        }
        func release() {
            open = true
            waiters.forEach { $0.resume() }
            waiters = []
        }
    }

    @MainActor final class Log {
        var events: [String] = []
    }

    private func settle() async {
        try? await Task.sleep(for: .milliseconds(50))
        for _ in 0..<10 { await Task.yield() }
    }

    @Test func sameKeyWaitsForTheRunningFetchInsteadOfStartingAnother() async {
        let fetches = SerialFetches<String?>()
        let gate = Gate()
        let log = Log()
        let work: @MainActor () async -> String? = {
            log.events.append("start")
            await gate.wait()
            return "rapor.pdf"
        }
        async let first = fetches.run("m1", work)
        await settle()
        async let second = fetches.run("m1", work)
        await settle()
        #expect(fetches.isRunning("m1"))
        gate.release()
        let results = await [first, second]
        #expect(results == ["rapor.pdf", "rapor.pdf"])
        #expect(log.events == ["start"])
        #expect(!fetches.isRunning("m1"))
    }

    @Test func differentKeysRunOneAfterAnother() async {
        let fetches = SerialFetches<String?>()
        let gateA = Gate()
        let log = Log()
        async let a = fetches.run("a") {
            log.events.append("a-start")
            await gateA.wait()
            log.events.append("a-end")
            return "a"
        }
        await settle()
        async let b = fetches.run("b") {
            log.events.append("b-start")
            return "b"
        }
        await settle()
        #expect(log.events == ["a-start"])
        gateA.release()
        let results = await [a, b]
        #expect(results == ["a", "b"])
        #expect(log.events == ["a-start", "a-end", "b-start"])
    }

    @Test func aFailedFetchDoesNotBlockTheQueue() async {
        let fetches = SerialFetches<String?>()
        let first = await fetches.run("a") { nil }
        #expect(first == nil)
        let retry = await fetches.run("a") { "a" }
        #expect(retry == "a")
        let other = await fetches.run("b") { "b" }
        #expect(other == "b")
    }
}
