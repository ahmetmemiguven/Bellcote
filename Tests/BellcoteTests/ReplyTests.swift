import CoreGraphics
import Testing
@testable import Bellcote

struct ReplyTests {
    private func msg(out: Bool = false, text: String = "", media: Bool = false,
                     sender: String = "", attachment: MessageMedia? = nil) -> ChatMessage {
        ChatMessage(id: "m1", system: false, outgoing: out, text: text, media: media, time: "12:00",
                    sender: sender, quote: "", status: "", attachment: attachment)
    }

    @Test func authorIsYouForOutgoingSenderInGroupsElseChat() {
        #expect(ReplyTarget.make(msg(out: true, text: "a"), chatKey: "k", chatTitle: "Ayşe").author == "You")
        #expect(ReplyTarget.make(msg(text: "a", sender: "Ali"), chatKey: "k", chatTitle: "Grup").author == "Ali")
        #expect(ReplyTarget.make(msg(text: "a"), chatKey: "k", chatTitle: "Ayşe").author == "Ayşe")
        #expect(ReplyTarget.make(msg(out: true, text: "a"), chatKey: "k", chatTitle: "Ayşe").isOwn)
        #expect(!ReplyTarget.make(msg(text: "a", sender: "Ali"), chatKey: "k", chatTitle: "Grup").isOwn)
        // A contact named like your own label is still someone else.
        #expect(!ReplyTarget.make(msg(text: "a", sender: "You"), chatKey: "k", chatTitle: "Grup").isOwn)
    }

    @Test func excerptIsFirstNonEmptyLineOrMediaLabel() {
        #expect(ReplyTarget.excerpt(of: msg(text: "\n  merhaba\nikinci satır")) == "merhaba")
        let doc = MessageMedia(kind: .document, fileName: "rapor.pdf")
        #expect(ReplyTarget.excerpt(of: msg(media: true, attachment: doc)) == doc.label)
        #expect(ReplyTarget.excerpt(of: msg(media: true)) == "Media")
    }

    @Test func verticalScrollIsLeftToTheList() {
        var s = ReplySwipe()
        s.begin()
        let r1 = s.move(dx: 1, dy: 6)
        #expect(!r1)
        let r2 = s.move(dx: 40, dy: 0)
        #expect(!r2) // axis locked: later horizontal movement is not swallowed either
        #expect(s.offset == 0)
        let r3 = s.end()
        #expect(!r3)
    }

    @Test func horizontalSwipePastThresholdReplies() {
        var s = ReplySwipe()
        s.begin()
        let r4 = s.move(dx: 20, dy: 2)
        #expect(r4)
        #expect(!s.armed)
        let r5 = s.move(dx: 50, dy: 0)
        #expect(r5)
        #expect(s.armed)
        #expect(s.offset > ReplySwipe.threshold && s.offset <= ReplySwipe.maxOffset)
        let r6 = s.end()
        #expect(r6)
        #expect(s.offset == 0)
    }

    @Test func shortOrLeftwardSwipeDoesNothing() {
        var s = ReplySwipe()
        s.begin()
        _ = s.move(dx: 30, dy: 0)
        let r7 = s.end()
        #expect(!r7)
        s.begin()
        _ = s.move(dx: -30, dy: 0)
        #expect(s.offset == 0)
        let r8 = s.end()
        #expect(!r8)
    }

    @Test func offsetNeverPassesMaximum() {
        var s = ReplySwipe()
        s.begin()
        _ = s.move(dx: 1000, dy: 0)
        #expect(s.offset == ReplySwipe.maxOffset)
    }
}
