import Foundation
import Testing
import AppAccess
@testable import Bellcote

/// While the access policy blocks chat actions, nothing reaches WhatsApp even if a key press gets
/// through to the composer or a confirmation card behind the lock overlay.
@MainActor
struct LockedChatActionsTests {
    private func locked() -> (AppState, WebController) {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        state.access = .ended
        return (state, WebController(state: state))
    }

    @Test func sendIsRefused() {
        let (_, web) = locked()
        var result: WebController.SendResult?
        web.send("hi", to: "Alex") { result = $0 }
        #expect(result == .failed)
    }

    @Test func openChatIsRefused() {
        let (_, web) = locked()
        var opened: Bool?
        web.openChat(title: "Alex") { opened = $0 }
        #expect(opened == false)
    }

    @Test func composerIsNotFocused() {
        let (state, web) = locked()
        state.setLoggedIn(true)
        let before = state.focusRequest
        web.focus()
        #expect(state.focusRequest == before)
    }

    @Test func filesAreNotSent() async {
        let (_, web) = locked()
        await web.sendFiles(DropPlan(documents: [URL(fileURLWithPath: "/tmp/x.txt")]), to: "Alex")
        #expect(web.media.upload == .idle)
    }

    @Test func lockingClearsSearchAndPendingCards() {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let web = WebController(state: state)
        state.beginSearch()
        web.media.pendingLink = URL(string: "https://example.com")
        state.access = .ended
        web.accessChanged(state.accessPolicy)
        #expect(!state.searchActive)
        #expect(web.media.pendingLink == nil)
        #expect(web.media.pendingSend == nil)
    }
}
