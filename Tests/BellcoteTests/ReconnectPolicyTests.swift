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

    /// Asks every 5 s like the timer; returns the seconds after `t0` at which it retried.
    private func retries(_ p: inout ReconnectPolicy, until end: Int, stalled: (Int) -> Bool = { _ in true },
                         online: Bool = true) -> [Int] {
        var times: [Int] = []
        for s in stride(from: 0, through: end, by: 5)
            where p.shouldRetry(stalled: stalled(s), online: online, now: t0 + TimeInterval(s)) { times.append(s) }
        return times
    }

    @Test func aStalledLoadIsRetriedWithGrowingPauses() {
        var p = ReconnectPolicy()
        // Each retry starts counting again at the next check (5 s later).
        #expect(retries(&p, until: 1200) == [10, 45, 110, 235, 540, 845, 1150])
    }

    @Test func aLoadThatMovesAgainIsNotInterrupted() {
        var p = ReconnectPolicy()
        #expect(retries(&p, until: 60, stalled: { $0 % 10 == 0 }).isEmpty)
        #expect(p.retries == 0)
    }

    @Test func offlineNeverRetries() {
        var p = ReconnectPolicy()
        #expect(retries(&p, until: 600, online: false).isEmpty)
    }

    @Test func aPageThatCameUpStartsWithTheShortPauseAgain() {
        var p = ReconnectPolicy()
        _ = retries(&p, until: 300)
        #expect(p.retries > 1)
        p.pageCameUp()
        #expect(p.retries == 0)
        #expect(retries(&p, until: 10) == [10])
    }

    @Test func aReconnectRightAfterAnAutomaticRetryWaits() {
        var p = ReconnectPolicy()
        _ = retries(&p, until: 10)
        let again = p.shouldReload(hasChats: false, showsQR: false, stalled: true, now: t0 + 12)
        #expect(!again)
    }

    /// A signed-in account without chats must not be reloaded over and over.
    @Test func anEmptyChatListStillCountsAsSignedIn() {
        #expect(WebController.showsSignedIn(["type": "state", "loggedIn": true, "chats": [[String: Any]]()]))
        #expect(WebController.showsSignedIn(["type": "login", "loggedIn": true, "qr": false]))
        #expect(!WebController.showsSignedIn(["type": "login", "loggedIn": false, "qr": false]))
        #expect(!WebController.showsSignedIn(["type": "startup", "percent": 40, "text": "WhatsApp"]))
    }

    // A page that never came up is rebuilt on Retry: its process keeps the scripts that failed to load.
    @Test func onlyChatsOrTheQRCodeProveThePageCameUp() {
        #expect(WebController.showsPageCameUp(["type": "state", "loggedIn": true, "chats": [["title": "A"]]]))
        #expect(WebController.showsPageCameUp(["type": "login", "loggedIn": false, "qr": true]))
        #expect(!WebController.showsPageCameUp(["type": "state", "loggedIn": true, "chats": [[String: Any]]()]))
        #expect(!WebController.showsPageCameUp(["type": "login", "loggedIn": false, "qr": false]))
        #expect(!WebController.showsPageCameUp(["type": "startup", "percent": 40, "text": "WhatsApp"]))
        #expect(!WebController.showsPageCameUp(["type": "notify", "id": "x"]))
    }
}
