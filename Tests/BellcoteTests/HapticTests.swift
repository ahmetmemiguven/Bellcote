import Foundation
import Testing
@testable import Bellcote

struct HapticTests {
    @Test func offsetsPerPattern() {
        #expect(HapticSchedule.offsets(for: .off).isEmpty)
        #expect(HapticSchedule.offsets(for: .single) == [0])
        #expect(HapticSchedule.offsets(for: .double) == [0, 0.12])
        #expect(HapticSchedule.offsets(for: .triple) == [0, 0.12, 0.24])
        #expect(HapticSchedule.offsets(for: .long).count == 6)
        #expect(HapticSchedule.offsets(for: .long).last! <= 0.4)
    }

    private let t0 = Date(timeIntervalSince1970: 1_000)

    @Test func offNeverPlays() {
        #expect(!HapticSchedule.shouldPlay(pattern: .off, onlyWhenClosed: false,
                                           popoverOpen: false, now: t0, lastPlayed: nil))
    }

    @Test func skipsWhilePopoverOpen() {
        #expect(!HapticSchedule.shouldPlay(pattern: .single, onlyWhenClosed: true,
                                           popoverOpen: true, now: t0, lastPlayed: nil))
        #expect(HapticSchedule.shouldPlay(pattern: .single, onlyWhenClosed: false,
                                          popoverOpen: true, now: t0, lastPlayed: nil))
    }

    @Test func cooldownDropsBurst() {
        let last = t0
        #expect(!HapticSchedule.shouldPlay(pattern: .single, onlyWhenClosed: true, popoverOpen: false,
                                           now: t0.addingTimeInterval(0.5), lastPlayed: last))
        #expect(HapticSchedule.shouldPlay(pattern: .single, onlyWhenClosed: true, popoverOpen: false,
                                          now: t0.addingTimeInterval(1.0), lastPlayed: last))
    }

    @Test func clockGoingBackwardsStillPlays() {
        #expect(HapticSchedule.shouldPlay(pattern: .single, onlyWhenClosed: true, popoverOpen: false,
                                          now: t0, lastPlayed: t0.addingTimeInterval(60)))
    }

    private func msg(_ id: String, out: Bool = false, system: Bool = false) -> ChatMessage {
        ChatMessage(id: id, system: system, outgoing: out, text: id, media: false,
                    time: "", sender: "", quote: "", status: "")
    }

    @Test func newIncomingAtTheBottomCounts() {
        #expect(HapticSchedule.gainedIncoming(previous: [msg("a")], current: [msg("a"), msg("b")]))
    }

    @Test func ownSystemOlderAndFirstLoadDoNotCount() {
        #expect(!HapticSchedule.gainedIncoming(previous: [msg("a")], current: [msg("a"), msg("b", out: true)]))
        #expect(!HapticSchedule.gainedIncoming(previous: [msg("a")], current: [msg("a"), msg("s", system: true)]))
        #expect(!HapticSchedule.gainedIncoming(previous: [msg("b")], current: [msg("a"), msg("b")]))
        #expect(!HapticSchedule.gainedIncoming(previous: [], current: [msg("a")]))
        #expect(!HapticSchedule.gainedIncoming(previous: [msg("a"), msg("b")], current: [msg("a"), msg("b")]))
    }
}
