import Testing
@testable import Bellcote

struct MotionTests {
    @Test func motionIsSmoothAndReduceMotionCrossfades() {
        #expect(Motion.style(reduceMotion: false) == .smooth)
        #expect(Motion.style(reduceMotion: true) == .crossfade)
    }

    @Test func windowTimingNeverOvershoots() {
        for style in [Motion.Style.smooth, .crossfade] {
            for opening in [true, false] {
                let timing = Motion.windowTiming(style, opening: opening)
                #expect(timing.controlPoints.count == 4)
                #expect(timing.controlPoints.allSatisfy { $0 <= 1 })
                #expect(timing.duration > 0 && timing.duration < 0.5)
            }
        }
    }
}
