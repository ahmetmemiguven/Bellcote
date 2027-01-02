import CoreGraphics
import Testing
@testable import Bellcote

@MainActor struct RowHeightsTests {
    private let drawn = ["a", "b", "c", "d"]

    private func list(offset: CGFloat) -> RowHeights {
        let rows = RowHeights()
        for id in drawn { #expect(rows.changed(id, to: 100, drawn: drawn, keeps: true) == nil) }
        rows.offset = offset
        return rows
    }

    @Test func aPhotoThatGrowsAboveTheScreenMovesTheListByAsMuch() {
        let rows = list(offset: 300) // a and b end at 136 and 242
        #expect(rows.changed("a", to: 220, drawn: drawn, keeps: true) == 420)
    }

    @Test func rowsThatChangeTogetherAddUp() {
        let rows = list(offset: 300)
        #expect(rows.changed("b", to: 220, drawn: drawn, keeps: true) == 420)
        #expect(rows.changed("a", to: 150, drawn: drawn, keeps: true) == 470)
        #expect(rows.changed("a", to: 100, drawn: drawn, keeps: true) == 420)
    }

    @Test func rowsOnOrBelowTheScreenMoveNothing() {
        let rows = list(offset: 300) // c spans 248...348
        #expect(rows.changed("c", to: 220, drawn: drawn, keeps: true) == nil)
        #expect(rows.changed("d", to: 220, drawn: drawn, keeps: true) == nil)
        #expect(rows.offset == 300)
    }

    @Test func aChangeAlreadyCoveredIsNotCountedTwice() {
        let rows = list(offset: 300)
        rows.covered = true
        #expect(rows.changed("a", to: 220, drawn: drawn, keeps: true) == nil)
        rows.covered = false
        #expect(rows.changed("a", to: 230, drawn: drawn, keeps: true) == 310)
    }

    @Test func theHeightIsRememberedWhileNothingIsKept() {
        let rows = list(offset: 300)
        #expect(rows.changed("a", to: 220, drawn: drawn, keeps: false) == nil)
        #expect(rows.changed("a", to: 230, drawn: drawn, keeps: true) == 310)
    }

    @Test func knowsWhichRowsAreNearTheScreen() {
        let rows = list(offset: 0) // a ends at 140, b at 246, c spans 252...352, d starts at 358
        #expect(rows.near(0, of: 300, screen: 50, drawn: drawn) == 2..<3)
        #expect(rows.near(60, of: 300, screen: 50, drawn: drawn) == 1..<4)
        #expect(rows.near(1000, of: 300, screen: 50, drawn: drawn) == 0..<4)
    }

    @Test func rowsThatWentInAboveMoveTheListByWhatTheyAdded() {
        func place(_ offset: CGFloat, _ height: CGFloat) -> ListScroller.Place {
            .init(offset: offset, height: height, below: height - offset - 500)
        }
        #expect(place(100, 1400).shiftKeepingRows(from: place(100, 1000)) == 400)
        // shorter than the screen before: it can only go as far as its end
        #expect(place(0, 700).shiftKeepingRows(from: place(0, 400)) == 200)
        // rows out above, and the scroll view already moved a list that became too short
        #expect(place(100, 600).shiftKeepingRows(from: place(900, 1400)) == 0)
        #expect(place(900, 2000).shiftKeepingRows(from: place(900, 2400)) == -400)
        // the user scrolled on in between
        #expect(place(850, 2000).shiftKeepingRows(from: place(900, 2400)) == -400)
    }
}
