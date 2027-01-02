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
        #expect(frame.height == ViewerPanelLayout.height)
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

    @Test func clampsToVisibleScreen() {
        let tiny = CGRect(x: 0, y: 0, width: 500, height: 944)
        let frame = ViewerPanelLayout.frame(popover: popover(minX: 40), screen: tiny)
        #expect(frame.minX >= tiny.minX + GlassPopoverLayout.margin)
        #expect(frame.width <= tiny.width - 2 * GlassPopoverLayout.margin)
    }

    @Test func aShortPopoverStillGetsATallViewer() {
        let short = CGRect(x: 900, y: 500, width: 420, height: 360)
        let frame = ViewerPanelLayout.frame(popover: short, screen: CGRect(x: 0, y: 0, width: 1440, height: 875))
        #expect(frame.height == PopoverHeight.max)
        #expect(frame.maxY == short.maxY)
    }

    @Test func aLowScreenLimitsTheHeight() {
        let short = CGRect(x: 900, y: 230, width: 420, height: 360)
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 600)
        let frame = ViewerPanelLayout.frame(popover: short, screen: screen)
        #expect(frame.maxY == short.maxY)
        #expect(frame.minY >= screen.minY)
        #expect(frame.height > short.height)
    }

    // MARK: Grow origin

    private let popoverBounds = CGRect(x: 1000, y: 300, width: 420, height: 600)

    @Test func growsFromAThumbnailInsideThePopover() {
        let thumb = CGRect(x: 1100.4, y: 500, width: 200, height: 150)
        #expect(ViewerPanelLayout.growOrigin(thumbnail: thumb, shown: thumb, bounds: popoverBounds) == thumb.integral)
    }

    @Test func fadesWithoutAThumbnail() {
        #expect(ViewerPanelLayout.growOrigin(thumbnail: nil, shown: nil, bounds: popoverBounds) == nil)
        let thumb = CGRect(x: 1100, y: 500, width: 200, height: 150)
        #expect(ViewerPanelLayout.growOrigin(thumbnail: thumb, shown: nil, bounds: popoverBounds) == nil)
    }

    @Test func fadesWhenTheThumbnailIsScrolledOff() {
        let thumb = CGRect(x: 1100, y: 500, width: 200, height: 150)
        // The scroll view clips all of it, or most of it.
        #expect(ViewerPanelLayout.growOrigin(thumbnail: thumb, shown: .zero, bounds: popoverBounds) == nil)
        let sliver = CGRect(x: 1100, y: 500, width: 200, height: 40)
        #expect(ViewerPanelLayout.growOrigin(thumbnail: thumb, shown: sliver, bounds: popoverBounds) == nil)
        let most = CGRect(x: 1100, y: 500, width: 200, height: 100)
        #expect(ViewerPanelLayout.growOrigin(thumbnail: thumb, shown: most, bounds: popoverBounds) == thumb)
    }

    @Test func fadesWhenTheThumbnailIsOutsideThePopover() {
        let below = CGRect(x: 1100, y: 100, width: 200, height: 150)
        #expect(ViewerPanelLayout.growOrigin(thumbnail: below, shown: below, bounds: popoverBounds) == nil)
        let tiny = CGRect(x: 1100, y: 500, width: 4, height: 4)
        #expect(ViewerPanelLayout.growOrigin(thumbnail: tiny, shown: tiny, bounds: popoverBounds) == nil)
    }
}
