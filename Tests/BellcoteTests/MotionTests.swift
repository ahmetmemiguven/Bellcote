import Testing
@testable import Bellcote

struct MotionTests {
    @Test func characterAUsesSpring() {
        #expect(Motion.style(.a, reduceMotion: false) == .spring)
    }

    @Test func characterBUsesSmooth() {
        #expect(Motion.style(.b, reduceMotion: false) == .smooth)
    }

    @Test func reduceMotionAlwaysCrossfades() {
        #expect(Motion.style(.a, reduceMotion: true) == .crossfade)
        #expect(Motion.style(.b, reduceMotion: true) == .crossfade)
    }
}
