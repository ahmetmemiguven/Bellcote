import Foundation
import Testing
@testable import Bellcote

struct ReconnectPolicyTests {
    private let t0 = Date(timeIntervalSince1970: 1_000)

    @Test func retriesAStalledLoad() {
        var p = ReconnectPolicy()
        let ok = p.shouldReload(hasChats: false, showsQR: false, stalled: true, now: t0)
        #expect(ok)
    }

    @Test func leavesALoadedOrSigningInPageAlone() {
        var p = ReconnectPolicy()
        let loaded = p.shouldReload(hasChats: true, showsQR: false, stalled: true, now: t0)
        let qr = p.shouldReload(hasChats: false, showsQR: true, stalled: true, now: t0)
        let loading = p.shouldReload(hasChats: false, showsQR: false, stalled: false, now: t0)
        #expect(!loaded && !qr && !loading)
        #expect(p.lastReload == nil)
    }

    @Test func wakeAndNetworkTogetherReloadOnce() {
        var p = ReconnectPolicy()
        let first = p.shouldReload(hasChats: false, showsQR: false, stalled: true, now: t0)
        let second = p.shouldReload(hasChats: false, showsQR: false, stalled: true, now: t0 + 3)
        let later = p.shouldReload(hasChats: false, showsQR: false, stalled: true, now: t0 + ReconnectPolicy.minInterval)
        #expect(first && !second && later)
    }
}
