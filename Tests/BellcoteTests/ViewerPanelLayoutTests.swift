import AppKit
import Testing
@testable import Bellcote

struct ViewerPanelLayoutTests {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)

    private func popover(minX: CGFloat, height: CGFloat = 600) -> CGRect {
        CGRect(x: minX, y: 938 - height, width: 420, height: height)
    }

    private func insideScreen(_ frame: CGRect, _ screen: CGRect) -> Bool {
        screen.insetBy(dx: GlassPopoverLayout.margin, dy: 0).contains(frame)
    }

    @Test func opensOnTheLeft() {
        let pop = popover(minX: 1000)
        let frame = ViewerPanelLayout.frame(popover: pop, screen: screen)
        #expect(frame.maxX == pop.minX - GlassPopoverLayout.gap)
        #expect(frame.maxY == pop.maxY)
        #expect(frame.height == pop.height)
        #expect(frame.width == ViewerPanelLayout.width)
        #expect(insideScreen(frame, screen))
    }

    @Test func opensOnTheRightWhenLeftIsTooNarrow() {
        let pop = popover(minX: 100)
        let frame = ViewerPanelLayout.frame(popover: pop, screen: screen)
        #expect(frame.minX == pop.maxX + GlassPopoverLayout.gap)
        #expect(insideScreen(frame, screen))
    }

    @Test func overlapsWhenNeitherSideFits() {
        let narrow = CGRect(x: 0, y: 0, width: 1000, height: 944)
        let pop = popover(minX: 290)
        let frame = ViewerPanelLayout.frame(popover: pop, screen: narrow)
        #expect(frame.intersects(pop))
        #expect(frame.width == ViewerPanelLayout.width)
        #expect(insideScreen(frame, narrow))
    }

    @Test func followsPopoverHeight() {
        let pop = popover(minX: 1000, height: 360)
        let frame = ViewerPanelLayout.frame(popover: pop, screen: screen)
        #expect(frame.height == 360)
        #expect(frame.maxY == pop.maxY)
    }

    @Test func clampsToVisibleScreen() {
        let tiny = CGRect(x: 0, y: 0, width: 500, height: 944)
        let frame = ViewerPanelLayout.frame(popover: popover(minX: 40), screen: tiny)
        #expect(frame.minX >= tiny.minX + GlassPopoverLayout.margin)
        #expect(frame.width <= tiny.width - 2 * GlassPopoverLayout.margin)
    }
}
