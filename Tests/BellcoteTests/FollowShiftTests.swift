import CoreGraphics
import Testing
@testable import Bellcote

struct FollowShiftTests {
    private func metrics(height: CGFloat = 1800, open: CGFloat, distance: CGFloat) -> EndLanding.Metrics {
        .init(height: height, openHeight: open, distanceToEnd: distance)
    }

    @Test func listMovesWithTheBarThatTakesItsRoom() {
        #expect(metrics(open: 592, distance: 8).followShift(from: metrics(open: 600, distance: 0)) == 8)
        #expect(metrics(open: 600, distance: -8).followShift(from: metrics(open: 592, distance: 0)) == -8)
    }

    @Test func otherChangesAreLeftAlone() {
        let old = metrics(open: 600, distance: 0)
        #expect(metrics(open: 600, distance: 8).followShift(from: old) == nil) // a scroll
        #expect(metrics(height: 1850, open: 592, distance: 58).followShift(from: old) == nil) // a new row too
        #expect(metrics(open: 592, distance: 308).followShift(from: metrics(open: 600, distance: 300)) == nil) // scrolled up
        #expect(metrics(height: 300, open: 592, distance: -292).followShift(from: metrics(height: 300, open: 600, distance: 0)) == nil)
    }

    @Test func chatsFadeUnderThePlusButton() {
        #expect(StripScroll.edgeOpacity(x: 100, width: 54, visible: 300) == 1)
        #expect(StripScroll.edgeOpacity(x: 273, width: 54, visible: 300) == 0.5)
        #expect(StripScroll.edgeOpacity(x: 320, width: 54, visible: 300) == 0)
    }
}
