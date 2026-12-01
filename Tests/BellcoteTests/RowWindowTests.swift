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
        let list = rows(1...150)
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
        window.reveal(list)
        window.reveal(list)
        #expect(window.drawn(list).count == RowWindow.initial + 2 * RowWindow.step)
        window.trimBelow(list)
        #expect(window.drawn(list).count == RowWindow.maximum)
        #expect(window.hasHiddenBelow(list))
        #expect(window.drawn(list).first?.id == "m\(400 - RowWindow.initial - 2 * RowWindow.step + 1)")
    }

    @Test func rowsLeftOutBelowComeBackOnTheWayDown() {
        var window = RowWindow()
        let list = rows(1...400)
        window.update(old: [], new: list)
        window.reveal(list)
        window.reveal(list)
        window.trimBelow(list)
        let top = window.drawn(list).first?.id
        while window.extendDown(list) {}
        #expect(!window.hasHiddenBelow(list))
        #expect(window.drawn(list).first?.id == top)
        #expect(window.drawn(list).last?.id == "m400")
        // Not trimmed at the bottom while rows were hidden below; now it can be.
        let r4 = window.trim(list)
        #expect(r4)
        #expect(window.drawn(list).count == RowWindow.initial)
    }

    @Test func trimAboveKeepsTheNewestDrawnRows() {
        var window = RowWindow()
        let list = rows(1...400)
        window.update(old: [], new: list)
        window.reveal(list)
        window.reveal(list)
        window.trimBelow(list)
        window.extendDown(list)
        #expect(window.drawn(list).count == RowWindow.maximum + RowWindow.step)
        let last = window.drawn(list).last?.id
        let r5 = window.trimAbove(list)
        #expect(r5)
        #expect(window.drawn(list).count == RowWindow.maximum)
        #expect(window.drawn(list).last?.id == last)
        let r6 = window.trimAbove(list)
        #expect(!r6)
    }

    @Test func trimWaitsWhileRowsAreHiddenBelow() {
        var window = RowWindow()
        let list = rows(1...400)
        window.update(old: [], new: list)
        window.reveal(list)
        window.reveal(list)
        window.trimBelow(list)
        let r7 = window.trim(list)
        #expect(!r7)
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
        window.reveal(list)
        window.reveal(list)
        window.showNewest(list)
        #expect(window.drawn(list).count == RowWindow.initial)
        #expect(window.drawn(list).last?.id == "m400")
    }

    @Test func loadedOlderRowsAreDrawnWhenTheWholeListWasShown() {
        var window = RowWindow()
        let before = rows(50...80)
        window.update(old: [], new: before)
        #expect(!window.hasHidden(before))
        let after = rows(1...80)
        window.update(old: before, new: after)
        #expect(window.drawn(after).first?.id == "m1")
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

    @Test func trimCutsAGrownWindowBack() {
        var window = RowWindow()
        let list = rows(1...300)
        window.update(old: [], new: list)
        let r8 = window.trim(list)
        #expect(!r8) // not grown
        window.reveal(list)
        let r9 = window.trim(list)
        #expect(r9)
        #expect(window.drawn(list).count == RowWindow.initial)
        #expect(window.drawn(list).last?.id == "m300")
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
}
