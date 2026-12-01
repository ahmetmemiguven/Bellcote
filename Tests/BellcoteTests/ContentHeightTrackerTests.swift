import Foundation
import Testing
@testable import Bellcote

@MainActor
struct ContentHeightTrackerTests {
    @Test func spinnerMeasurementIsRejected() {
        var t = ContentHeightTracker()
        t.measured(120, chat: "A", accepted: false)
        #expect(t.contentHeight(for: "A") == nil)
    }

    @Test func zeroMeasurementKeepsPreviousHeight() {
        var t = ContentHeightTracker()
        t.measured(300, chat: "A", accepted: true)
        // Back from search: an empty total (0) arrives before the views are measured again.
        t.measured(0, chat: "A", accepted: true)
        #expect(t.contentHeight(for: "A") == 300)
    }

    @Test func oldChatHeightIgnoredAfterSwitch() {
        var t = ContentHeightTracker()
        t.measured(300, chat: "A", accepted: true)
        #expect(t.contentHeight(for: "A") == 300)
        // Switched to B before B is ready: A's measurement must not apply to B.
        t.measured(90, chat: "B", accepted: false)
        #expect(t.contentHeight(for: "B") == nil)
    }

    @Test func newChatHeightAccepted() {
        var t = ContentHeightTracker()
        t.measured(300, chat: "A", accepted: true)
        t.measured(410, chat: "B", accepted: true)
        #expect(t.contentHeight(for: "B") == 410)
        #expect(t.contentHeight(for: "A") == nil)
    }

    @Test func inputUsesStripAsChromeAndTaggedHeight() {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        state.applyChatList([ChatSummary(title: "A", avatar: "", pinned: false, unread: 0)],
                            current: "A", loggedIn: true)
        state.messagesChat = "A"
        var t = ContentHeightTracker()
        t.measured(200, chat: "A", accepted: state.chatReady)
        let input = PopoverController.heightInput(state: state, tracker: t)
        #expect(input == PopoverHeight.Input(loggedIn: true, chatsLoaded: true, searchActive: false,
                                             chatReady: true, chromeHeight: 78, contentHeight: 200))
        #expect(PopoverHeight.next(current: 720, input: input) == 360)
    }
}
