import CoreGraphics
import Testing
@testable import Bellcote

struct SettingsTabLayoutTests {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)
    private let strip: CGFloat = 78

    @Test func sitsOnTheRightEdgeCentredOnTheStrip() {
        let pop = CGRect(x: 500, y: 200, width: 420, height: 600)
        let p = SettingsTabLayout.placement(popover: pop, screen: screen, stripHeight: strip)
        #expect(p.side == .trailing)
        #expect(p.frame.minX == pop.maxX)
        #expect(p.frame.midY == pop.maxY - strip / 2)
    }

    @Test func flipsLeftWhenTheRevealedGearWouldLeaveTheScreen() {
        let pop = CGRect(x: screen.maxX - 8 - 420, y: 200, width: 420, height: 600)
        let p = SettingsTabLayout.placement(popover: pop, screen: screen, stripHeight: strip)
        #expect(p.side == .leading)
        #expect(p.frame.maxX == pop.minX)
        #expect(screen.contains(p.frame))
    }

    @Test func keepsItsHeightWhenThePopoverShrinks() {
        let tall = CGRect(x: 500, y: 200, width: 420, height: 600)
        let short = CGRect(x: 500, y: 500, width: 420, height: 300)
        let a = SettingsTabLayout.placement(popover: tall, screen: screen, stripHeight: strip)
        let b = SettingsTabLayout.placement(popover: short, screen: screen, stripHeight: strip)
        #expect(a.frame == b.frame)
    }

    @Test func onlyAThinSliverShowsWhileHidden() {
        let visible = SettingsTabLayout.gap + SettingsTabLayout.disk - SettingsTabLayout.hiddenShift
        #expect(visible == SettingsTabLayout.peek)
        #expect(SettingsTabLayout.peek < SettingsTabLayout.disk / 4)
    }

    @Test func hoverStripHugsThePopoverEdge() {
        let bounds = CGRect(origin: .zero, size: SettingsTabLayout.size)
        let right = SettingsTabLayout.hoverRect(in: bounds, side: .trailing, revealed: false)
        let left = SettingsTabLayout.hoverRect(in: bounds, side: .leading, revealed: false)
        #expect(right.minX == bounds.minX)
        #expect(left.maxX == bounds.maxX)
        #expect(SettingsTabLayout.hoverRect(in: bounds, side: .leading, revealed: true) == bounds)
    }
}
