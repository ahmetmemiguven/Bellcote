import CoreGraphics
import Testing
@testable import Bellcote

struct MenuBarGlassTests {
    @Test func offWithReducedMotionOrTransparencyAndOnSeveralDisplays() {
        #expect(MenuBarGlassPolicy.effects(reduceMotion: false, reduceTransparency: false))
        #expect(!MenuBarGlassPolicy.effects(reduceMotion: true, reduceTransparency: false))
        #expect(!MenuBarGlassPolicy.effects(reduceMotion: false, reduceTransparency: true))
        #expect(MenuBarGlassPolicy.pill(effects: true, displays: 1))
        #expect(!MenuBarGlassPolicy.pill(effects: true, displays: 2))
        #expect(!MenuBarGlassPolicy.pill(effects: false, displays: 1))
    }

    /// The frames measured at launch on a 1710 × 1112 screen: the status item starts off screen.
    @Test func pillStartsStrandedAndIsNotOnceInTheMenuBar() {
        let screens = [CGRect(x: 0, y: 0, width: 1710, height: 1112)]
        #expect(MenuBarGlassPolicy.stranded(panel: CGRect(x: -349, y: -130, width: 420, height: 130), screens: screens))
        #expect(!MenuBarGlassPolicy.stranded(panel: CGRect(x: 1074, y: 982, width: 420, height: 130), screens: screens))
    }

    @Test(arguments: [CGFloat(0.72), 1]) func springArrivesAndRests(damping: CGFloat) {
        var spring = GlassSpring(0)
        spring.target = 100
        for _ in 0..<120 { spring.step(1 / 60, response: 0.42, damping: damping) }
        #expect(spring.settled())
    }

    @Test func calmSpringNeverOvershoots() {
        var spring = GlassSpring(0), highest: CGFloat = 0
        spring.target = 100
        for _ in 0..<120 { spring.step(1 / 60, response: 0.42, damping: 1); highest = max(highest, spring.value) }
        #expect(highest <= 100)
    }

    @Test(arguments: [CGFloat(0.72), 1]) func droppedFramesDontChangeThePath(damping: CGFloat) {
        var even = GlassSpring(0), uneven = GlassSpring(0)
        even.target = 100
        uneven.target = 100
        for _ in 0..<6 { even.step(1 / 60, response: 0.42, damping: damping) }
        uneven.step(4 / 60, response: 0.42, damping: damping)
        uneven.step(2 / 60, response: 0.42, damping: damping)
        #expect(abs(even.value - uneven.value) < 0.001)
        #expect(abs(even.velocity - uneven.velocity) < 0.01)
    }

    @Test func pillGrowsWithAvatarsAndText() {
        let one = MenuBarGlassLayout.pillWidth(avatars: 1, textWidth: 0)
        #expect(one == MenuBarGlassLayout.pillHeight)
        #expect(MenuBarGlassLayout.pillWidth(avatars: 3, textWidth: 0) == one + 18)
        #expect(MenuBarGlassLayout.pillWidth(avatars: 1, textWidth: 50) > one + 50)
    }
}
