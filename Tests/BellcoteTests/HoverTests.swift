import Foundation
import Testing
@testable import Bellcote

@MainActor struct HoverTests {
    @Test func nextRowTakesTheButtonsFromTheOneBefore() {
        let owner = HoverOwner(), a = UUID(), b = UUID()
        var ended: [String] = []
        owner.claim(a) { ended.append("a") }
        owner.claim(a) { ended.append("a") }
        #expect(ended.isEmpty)
        owner.claim(b) { ended.append("b") }
        #expect(ended == ["a"])
        owner.release(a) // a late exit leaves b alone
        owner.claim(a) { ended.append("a") }
        #expect(ended == ["a", "b"])
        owner.release(a)
        owner.claim(b) {}
        #expect(ended == ["a", "b"])
    }

    @Test func openChatNameShowsThirteenCharacters() {
        #expect(OpenChatTitle.short("Mervan") == "Mervan")
        #expect(OpenChatTitle.short("1234567890123") == "1234567890123")
        #expect(OpenChatTitle.short("12345678901234") == "1234567890123…")
        #expect(OpenChatTitle.short("Weekend Trip Group") == "Weekend Trip…")
    }
}
