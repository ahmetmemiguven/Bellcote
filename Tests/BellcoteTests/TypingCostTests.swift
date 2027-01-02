import Foundation
import Observation
import Testing
@testable import Bellcote

/// The message list isn't lazy, so a view that builds it must not depend on the draft or the
/// reply: each key press, and the first frames of the reply bar's animation, would build every drawn bubble again.
@MainActor
struct TypingCostTests {
    private func openGroup(messages: Int) -> (AppState, WebController) {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        state.setLoggedIn(true)
        state.current = "Team"
        state.currentKey = "1@g.us"
        state.messagesChat = "Team"
        state.messages = (0..<messages).map {
            ChatMessage(id: "\($0)", system: false, outgoing: $0 % 3 == 0,
                        text: "Message \($0) with a few more words and https://example.com/\($0)", media: false,
                        time: "12:00", sender: "Person \($0 % 4)", quote: "", status: "", day: "07.12.2026")
        }
        return (state, WebController(state: state))
    }

    private final class Flag: @unchecked Sendable { var isSet = false }

    @Test func typingAndReplyingDoNotInvalidateTheMessageList() {
        let (state, web) = openGroup(messages: 3)
        let changed = Flag()
        withObservationTracking {
            _ = NativeChatView(state: state, web: web).body
        } onChange: { changed.isSet = true }
        state.setDraft("hi @a", for: state.currentKey)
        #expect(!changed.isSet)
        state.setReply(ReplyTarget.make(state.messages[0], chatKey: "1@g.us", chatTitle: "Team"))
        #expect(state.currentReply != nil)
        #expect(!changed.isSet)
        // The tracking works: a message does invalidate it.
        state.messages.removeLast()
        #expect(changed.isSet)
    }
}
