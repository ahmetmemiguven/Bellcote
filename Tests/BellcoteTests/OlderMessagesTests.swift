import Testing
@testable import Bellcote

struct OlderMessagesTests {
    @Test func parsesEveryBridgeStatus() {
        #expect(OlderLoadResult(["status": "ok", "added": 12]) == .added(12))
        #expect(OlderLoadResult(["status": "start", "phoneOnly": true]) == .reachedStart(phoneOnly: true))
        #expect(OlderLoadResult(["status": "start"]) == .reachedStart(phoneOnly: false))
        #expect(OlderLoadResult(["status": "chat-changed"]) == .chatChanged)
        #expect(OlderLoadResult(["status": "limit"]) == .limit)
        #expect(OlderLoadResult(["status": "no-scroller"]) == .failed)
        #expect(OlderLoadResult(nil) == .failed)
        #expect(OlderLoadResult("no-bridge") == .failed)
    }

    @Test func onlyOneLoadAtATime() {
        var older = OlderMessages()
        let started1 = older.begin(for: "A")
        #expect(started1)
        let started2 = older.begin(for: "A")
        #expect(!started2)
        older.finish(.added(7), for: "A")
        #expect(older.phase == .idle)
        let started3 = older.begin(for: "A")
        #expect(started3)
    }

    @Test func noChatMeansNoLoad() {
        var older = OlderMessages()
        let started4 = older.begin(for: nil)
        #expect(!started4)
    }

    @Test func retryIsAllowedAfterReachingTheStart() {
        var older = OlderMessages()
        _ = older.begin(for: "A")
        older.finish(.reachedStart(phoneOnly: false), for: "A")
        let auto = older.begin(for: "A")
        #expect(!auto)
        let retried = older.begin(for: "A", retry: true)
        #expect(retried)
        #expect(older.phase == .loading)
        let whileLoading = older.begin(for: "A", retry: true)
        #expect(!whileLoading)
    }

    @Test func reachingTheStartStopsFurtherLoads() {
        var older = OlderMessages()
        _ = older.begin(for: "A")
        older.finish(.reachedStart(phoneOnly: true), for: "A")
        #expect(older.phase == .reachedStart(phoneOnly: true))
        let started5 = older.begin(for: "A")
        #expect(!started5)
    }

    @Test func failureAndChatChangeAllowRetry() {
        var older = OlderMessages()
        _ = older.begin(for: "A")
        older.finish(.failed, for: "A")
        let started6 = older.begin(for: "A")
        #expect(started6)
        older.finish(.chatChanged, for: "A")
        #expect(older.phase == .idle)
    }

    @Test func switchingChatResetsAndIgnoresTheOldResult() {
        var older = OlderMessages()
        _ = older.begin(for: "A")
        older.show("B")
        #expect(older.phase == .idle)
        older.finish(.reachedStart(phoneOnly: false), for: "A") // A's late result
        #expect(older.phase == .idle)
        let started7 = older.begin(for: "B")
        #expect(started7)
    }

    @Test func startReachedInOneChatDoesNotBlockAnother() {
        var older = OlderMessages()
        _ = older.begin(for: "A")
        older.finish(.reachedStart(phoneOnly: false), for: "A")
        let started8 = older.begin(for: "B")
        #expect(started8)
    }

    @Test func autoLoadNeedsUserScrollTopAndOverflow() {
        #expect(OlderMessages.shouldAutoLoad(userScrolled: true, offsetY: 0, contentHeight: 1900, containerHeight: 500))
        #expect(OlderMessages.shouldAutoLoad(userScrolled: true, offsetY: 1000, contentHeight: 1900, containerHeight: 500))
        // first layout at launch: the user hasn't scrolled yet
        #expect(!OlderMessages.shouldAutoLoad(userScrolled: false, offsetY: 0, contentHeight: 1900, containerHeight: 500))
        #expect(!OlderMessages.shouldAutoLoad(userScrolled: true, offsetY: 1001, contentHeight: 1900, containerHeight: 500))
        // content fits: no scrolling, the button is used instead
        #expect(!OlderMessages.shouldAutoLoad(userScrolled: true, offsetY: 0, contentHeight: 400, containerHeight: 500))
    }

    @Test func scriptExposesLoadOlderAndUsesTheScroller() {
        #expect(Bridge.script.contains("loadOlder: () => loadOlder()"))
        // both scroll the same message pane, so they share a lock
        #expect(Bridge.script.contains("window.__wbScrollLock"))
        #expect(BridgeMedia.script.contains("window.__wbScrollLock"))
        #expect(Bridge.script.contains("qk('messageScroller')"))
        #expect(Selectors.entry("messageScroller") != nil)
    }

    @Test func autoLoadFiresOncePerGesture() {
        var older = OlderMessages()
        older.gestureBegan()
        let r1 = older.beginAuto(for: "Ali")
        #expect(r1)
        // pulls while it loads are ignored, not queued
        older.gestureBegan()
        let r2 = older.beginAuto(for: "Ali")
        #expect(!r2)
        older.finish(.added(20), for: "Ali")
        // the same gesture continuing after the load does not chain another one
        let r3 = older.beginAuto(for: "Ali")
        #expect(!r3)
        older.gestureBegan()
        let r5 = older.beginAuto(for: "Ali")
        #expect(r5)
    }

    @Test func rowsFilledInAboveTheScreenAreNoticed() {
        let old = ["a", "b", "c", "d"]
        #expect(MessageListChange.addsAbove(2, old: old, new: ["a", "x", "b", "c", "d"]))
        #expect(!MessageListChange.addsAbove(2, old: old, new: ["a", "b", "c", "x", "d", "e"]))
        #expect(!MessageListChange.addsAbove(2, old: old, new: ["b", "c", "d"]))
        #expect(!MessageListChange.addsAbove(2, old: old, new: ["a", "b", "d"]))
        #expect(!MessageListChange.addsAbove(0, old: [], new: ["a"]))
    }

    @Test func chatSwitchDisarms() {
        var older = OlderMessages()
        older.gestureBegan()
        older.show("Veli")
        let r6 = older.beginAuto(for: "Veli")
        #expect(!r6)
    }

    @Test func frontInsertNeedsTheOldFirstRowFurtherDown() {
        #expect(MessageListChange.isFrontInsert(old: ["c", "d"], new: ["a", "b", "c", "d"]))
        #expect(!MessageListChange.isFrontInsert(old: ["c", "d"], new: ["c", "d", "e"]))
        // another chat
        #expect(!MessageListChange.isFrontInsert(old: ["c", "d"], new: ["x", "y"]))
        #expect(!MessageListChange.isFrontInsert(old: [], new: ["a"]))
    }

    @Test func appendNeedsTheOldLastRowFurtherUp() {
        #expect(MessageListChange.isAppend(old: ["a", "b"], new: ["a", "b", "c"]))
        #expect(MessageListChange.isAppend(old: [], new: ["a"]))
        // the newest rows dropped out: not an append, so no jump to the bottom
        #expect(!MessageListChange.isAppend(old: ["a", "b", "c"], new: ["z", "a", "b"]))
        #expect(!MessageListChange.isAppend(old: ["a", "b"], new: ["z", "a", "b"]))
        // another chat opened
        #expect(MessageListChange.isAppend(old: ["a"], new: ["x", "y"]) == false)
    }

    private func row(_ id: String, system: Bool = false) -> ChatMessage {
        ChatMessage(id: id, system: system, outgoing: false, text: id, media: false,
                    time: "", sender: "", quote: "", status: "")
    }

    @Test func sameDayLoadIsAFrontInsertDespiteTheSharedDivider() {
        let old = MessageListChange.messageIDs([row("sys-Today", system: true), row("c"), row("d")])
        let new = MessageListChange.messageIDs([row("sys-Today", system: true), row("a"), row("b"),
                                                row("c"), row("d")])
        #expect(MessageListChange.isFrontInsert(old: old, new: new))
    }

    @Test func chatsSharingADividerAreAReplacement() {
        let old = MessageListChange.messageIDs([row("sys-Today", system: true), row("c"), row("d")])
        let new = MessageListChange.messageIDs([row("x"), row("sys-Today", system: true), row("y")])
        #expect(MessageListChange.isReplacement(old: old, new: new))
        #expect(!MessageListChange.isFrontInsert(old: old, new: new))
        #expect(!MessageListChange.isAppend(old: old, new: new))
        #expect(!MessageListChange.isReplacement(old: ["a", "b"], new: ["a", "b", "c"]))
    }

    @Test func theLimitStopsEveryLoadUntilAnotherChat() {
        var older = OlderMessages()
        _ = older.begin(for: "A")
        older.finish(.limit, for: "A")
        #expect(older.phase == .limit)
        let auto = older.begin(for: "A")
        #expect(!auto)
        let retried = older.begin(for: "A", retry: true)
        #expect(!retried)
        older.gestureBegan()
        let pulled = older.beginAuto(for: "A")
        #expect(!pulled)
        older.show("B")
        #expect(older.phase == .idle)
    }

    @Test func bridgeStopsAtTheRowLimitAndHoldsNewerRows() {
        #expect(Bridge.script.contains("if (history.length >= ROW_CACHE_MAX) return { status: 'limit' };"))
        #expect(Bridge.script.contains("tailHoldUntil = Date.now() + TAIL_HOLD_MS"))
        // a load that ends at the limit with no new message kept is the limit too, not the start
        let tail = Bridge.script.components(separatedBy: "if (added > 0) return { status: 'ok', added: added };").last ?? ""
        #expect(tail.contains("if (history.length >= ROW_CACHE_MAX) return { status: 'limit' };"))
    }
}
