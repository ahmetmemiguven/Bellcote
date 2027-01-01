import CoreGraphics
import Foundation
import Testing
@testable import Bellcote

/// Issue #10: every chat archived gave a false "WhatsApp Web changed", and an open chat couldn't be closed.
@MainActor
struct NoChatTests {
    private func freshState() -> AppState {
        AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    }

    private func chat(_ title: String) -> ChatSummary {
        ChatSummary(title: title, avatar: "", pinned: false, unread: 0)
    }

    @Test func emptyListIsNotABrokenPage() {
        var h = SelectorHealth()
        let empty = HealthReport(loggedIn: true, chatOpen: false, chatList: false, listEmpty: true,
                                 messageList: false, composer: false)
        for _ in 0..<20 { h.record(empty) }
        #expect(h.brokenParts.isEmpty)
    }

    @Test func missingRowsStillBreakWithoutTheEmptySignal() {
        var h = SelectorHealth()
        let missing = HealthReport(loggedIn: true, chatOpen: false, chatList: false,
                                   messageList: false, composer: false)
        for _ in 0..<SelectorHealth.threshold { h.record(missing) }
        #expect(h.brokenParts == [.chatList])
    }

    @Test func healthReportReadsListEmpty() {
        let dict: [String: Any] = ["type": "health", "loggedIn": true, "chatList": false, "listEmpty": true,
                                   "messageList": false, "composer": false]
        #expect(HealthReport(dict)?.listEmpty == true)
        var old = dict
        old["listEmpty"] = nil
        #expect(HealthReport(old)?.listEmpty == false)
    }

    @Test func emptyListShowsTheNoChatCard() {
        let s = freshState()
        s.applyChatList([], current: nil, loggedIn: true, listEmpty: true)
        #expect(s.chatListEmpty)
        #expect(s.showsNoChat)
        s.applyChatList([chat("a")], current: nil, loggedIn: true, listEmpty: true)
        #expect(!s.chatListEmpty) // a chat is shown, whatever the page said
        #expect(!s.showsNoChat)
    }

    @Test func closedChatShowsTheCardAndIsRemembered() {
        let d = UserDefaults(suiteName: UUID().uuidString)!
        let s = AppState(defaults: d)
        s.applyChatList([chat("a")], current: nil, loggedIn: true)
        #expect(!s.showsNoChat)
        s.chatClosed = true
        #expect(s.showsNoChat)
        #expect(AppState(defaults: d).chatClosed)
        s.applyChatList([chat("a")], current: "a", loggedIn: true)
        #expect(!s.showsNoChat) // a chat is open again
    }

    @Test func noChatCardGetsItsOwnHeight() {
        let input = PopoverHeight.Input(loggedIn: true, chatsLoaded: false, searchActive: false, chatReady: false,
                                        noChat: true, chromeHeight: 150, contentHeight: 200)
        #expect(PopoverHeight.next(current: 720, input: input) == PopoverHeight.min)
    }
}
