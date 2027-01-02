import Testing
@testable import Bellcote

struct RowWindowTests {
    private func rows(_ range: ClosedRange<Int>, prefix: String = "m") -> [ChatMessage] {
        range.map { ChatMessage(id: "\(prefix)\($0)", system: false, outgoing: false, text: "\($0)", media: false,
                                time: "12:00", sender: "", quote: "", status: "") }
    }

    private func ids(_ slice: ArraySlice<ChatMessage>) -> [String] { slice.map(\.id) }

    @Test func drawsOnlyTheNewestRowsAtFirst() {
        var window = RowWindow()
        let list = rows(1...200)
        window.update(old: [], new: list)
        #expect(window.drawn(list).count == RowWindow.initial)
        #expect(window.drawn(list).last?.id == "m200")
        #expect(window.hasHidden(list))
    }

    @Test func shortChatsDrawEverything() {
        var window = RowWindow()
        let list = rows(1...20)
        window.update(old: [], new: list)
        #expect(window.drawn(list).count == 20)
        #expect(!window.hasHidden(list))
    }

    @Test func aNewMessageGrowsTheWindowInsteadOfPushingOutItsTopRow() {
        var window = RowWindow()
        let before = rows(1...200)
        window.update(old: [], new: before)
        let top = window.drawn(before).first?.id
        let after = rows(1...201)
        window.update(old: before, new: after)
        #expect(window.drawn(after).first?.id == top)
        #expect(window.drawn(after).count == RowWindow.initial + 1)
    }

    @Test func revealDrawsAStepMoreUntilTheStart() {
        var window = RowWindow()
        let list = rows(1...(RowWindow.initial + RowWindow.step + 1))
        window.update(old: [], new: list)
        let r1 = window.reveal(list)
        #expect(r1)
        #expect(window.drawn(list).count == RowWindow.initial + RowWindow.step)
        let r2 = window.reveal(list)
        #expect(r2)
        #expect(window.drawn(list).first?.id == "m1")
        let r3 = window.reveal(list)
        #expect(!r3)
    }

    @Test func pastTheMaximumTheNewestRowsDropOutBelow() {
        var window = RowWindow()
        let list = rows(1...400)
        window.update(old: [], new: list)
        window.reveal(list, count: 80)
        #expect(window.drawn(list).count == RowWindow.initial + 80)
        window.trimBelow(list, keeping: 100)
        #expect(window.drawn(list).count == 100)
        #expect(window.hasHiddenBelow(list))
        #expect(window.drawn(list).first?.id == "m\(400 - RowWindow.initial - 80 + 1)")
    }

    @Test func rowsLeftOutBelowComeBackOnTheWayDown() {
        var window = RowWindow()
        let list = rows(1...400)
        window.update(old: [], new: list)
        window.reveal(list, count: 80)
        window.trimBelow(list, keeping: 100)
        let top = window.drawn(list).first?.id
        while window.extendDown(list) {}
        #expect(!window.hasHiddenBelow(list))
        #expect(window.drawn(list).first?.id == top)
        #expect(window.drawn(list).last?.id == "m400")
    }

    @Test func trimAboveKeepsTheNewestDrawnRows() {
        var window = RowWindow()
        let list = rows(1...400)
        window.update(old: [], new: list)
        window.reveal(list, count: 80)
        window.trimBelow(list, keeping: 100)
        window.extendDown(list)
        #expect(window.drawn(list).count == 100 + RowWindow.step)
        let last = window.drawn(list).last?.id
        let r5 = window.trimAbove(list, keeping: 100)
        #expect(r5)
        #expect(window.drawn(list).count == 100)
        #expect(window.drawn(list).last?.id == last)
        let r6 = window.trimAbove(list, keeping: 100)
        #expect(!r6)
    }


    @Test func aNewMessageIsNeverCutOffBelow() {
        var window = RowWindow()
        let before = rows(1...300)
        window.update(old: [], new: before)
        window.reveal(before)
        let after = rows(1...301)
        window.update(old: before, new: after)
        #expect(window.drawn(after).last?.id == "m301")
        #expect(!window.hasHiddenBelow(after))
    }

    @Test func showNewestStartsOverAtTheBottom() {
        var window = RowWindow()
        let list = rows(1...400)
        window.update(old: [], new: list)
        window.reveal(list, count: 80)
        window.showNewest(list)
        #expect(window.drawn(list).count == RowWindow.initial)
        #expect(window.drawn(list).last?.id == "m400")
    }


    @Test func loadedOlderRowsWaitAboveTheWindowAndComeInSteps() {
        var window = RowWindow()
        let before = rows(50...80)
        window.update(old: [], new: before)
        #expect(!window.hasHidden(before))
        let after = rows(1...80)
        window.update(old: before, new: after)
        #expect(window.drawn(after).first?.id == "m50")
        window.reveal(after)
        #expect(window.drawn(after).first?.id == "m\(50 - RowWindow.step)")
    }

    /// A notice at the start of the chat moves up with the older rows; the window must not follow it there.
    @Test func aNoticeThatMovesUpDoesNotPullTheWindowAlong() {
        var window = RowWindow()
        let notice = ChatMessage(id: "notice", system: true, outgoing: false, text: "", media: false,
                                 time: "", sender: "", quote: "", status: "")
        let before = [notice] + rows(50...80)
        window.update(old: [], new: before)
        #expect(window.drawn(before).first?.id == "notice")
        let after = [notice] + rows(1...80)
        window.update(old: before, new: after)
        #expect(window.drawn(after).first?.id == "m50")
    }

    @Test func olderRowsStayHiddenWhileTheWindowDoesntReachTheStart() {
        var window = RowWindow()
        let before = rows(50...200)
        window.update(old: [], new: before)
        let top = window.drawn(before).first?.id
        let after = rows(1...200)
        window.update(old: before, new: after)
        #expect(window.drawn(after).first?.id == top)
    }


    @Test func aDeletedFloorRowKeepsTheNextDrawnRow() {
        var window = RowWindow()
        let before = rows(1...200)
        window.update(old: [], new: before)
        let drawn = ids(window.drawn(before))
        let after = before.filter { $0.id != drawn[0] }
        window.update(old: before, new: after)
        #expect(window.drawn(after).first?.id == drawn[1])
    }

    @Test func anotherChatStartsAFreshWindow() {
        var window = RowWindow()
        let a = rows(1...300)
        window.update(old: [], new: a)
        window.reveal(a)
        let b = rows(1...300, prefix: "b")
        window.update(old: a, new: b)
        #expect(window.drawn(b).count == RowWindow.initial)
        #expect(window.drawn(b).last?.id == "b300")
    }

    @Test func emptyListClearsTheFloor() {
        var window = RowWindow()
        let list = rows(1...10)
        window.update(old: [], new: list)
        window.update(old: list, new: [])
        #expect(window.floor == nil && window.ceiling == nil)
        #expect(window.drawn([]).isEmpty)
    }

    @Test func anOpenedChatDrawsAFewRowsAndMoreOnTheWayUp() {
        var window = RowWindow()
        let list = rows(1...200)
        window.showNewest(list, count: RowWindow.first)
        #expect(window.drawn(list).count == RowWindow.first)
        #expect(window.drawn(list).last?.id == "m200")
        window.reveal(list)
        #expect(window.drawn(list).count == RowWindow.first + RowWindow.step)
    }
}
