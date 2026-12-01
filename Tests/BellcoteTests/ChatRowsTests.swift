import Testing
@testable import Bellcote

/// Rows are built once from the messages. SwiftUI can redraw an old row after the list shrinks,
/// and indexing the array from it crashed.
@MainActor
struct ChatRowsTests {
    private func msg(_ id: String, sender: String = "", system: Bool = false) -> ChatMessage {
        ChatMessage(id: id, system: system, outgoing: false, text: id, media: false,
                    time: "", sender: sender, quote: "", status: "")
    }

    @Test func senderShowsOnlyOnTheFirstOfARun() {
        let rows = NativeChatView.rows([msg("1", sender: "Ali"), msg("2", sender: "Ali"),
                                        msg("3", sender: "Veli"), msg("4", system: true),
                                        msg("5", sender: "Veli"), msg("6")])
        #expect(rows.map(\.showSender) == [true, false, true, false, true, false])
        #expect(rows.map(\.msg.id) == ["1", "2", "3", "4", "5", "6"])
    }

    @Test func emptyAndShrinkingListsAreSafe() {
        #expect(NativeChatView.rows([]).isEmpty)
        let long = NativeChatView.rows((0..<50).map { msg("\($0)", sender: "A") })
        let short = NativeChatView.rows([msg("x", sender: "A")])
        #expect(long.count == 50)
        #expect(short.map(\.showSender) == [true])
    }
}
