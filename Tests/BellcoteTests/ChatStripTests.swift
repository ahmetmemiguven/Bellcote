import SwiftUI
import Testing
@testable import Bellcote

@MainActor struct ChatStripTests {
    private func chat(_ title: String, pinned: Bool = false, jid: String = "") -> ChatSummary {
        ChatSummary(title: title, avatar: "", pinned: pinned, unread: 0, jid: jid)
    }

    private func freshState() -> AppState {
        AppState(defaults: UserDefaults(suiteName: "ChatStripTests-\(UUID().uuidString)")!)
    }

    @Test func openChatComesFirstAndTheRestKeepTheirOrder() {
        let items = StripItem.items(strip: ["a", "b", "c", "d"].map { chat($0) }, open: chat("c"))
        #expect(items.map(\.chat.title) == ["c", "a", "b", "d"])
        #expect(items.map(\.isOpen) == [true, false, false, false])
    }

    @Test func shortcutsFollowTheStripOrderNotTheDrawnOne() {
        let strip = (1...11).map { chat("c\($0)") }
        let items = StripItem.items(strip: strip, open: strip[2])
        #expect(items.first?.shortcut == "⌘3")
        #expect(items[1].shortcut == "⌘1")
        #expect(items.last?.shortcut == nil)
        // Every label opens the chat it is shown on.
        for item in items {
            guard let digit = item.shortcut?.last?.wholeNumberValue else { continue }
            #expect(KeyboardNav.chat(forDigit: digit, in: strip) == item.chat)
        }
    }

    @Test func anOpenChatOutsideTheStripIsAddedWithoutAShortcut() {
        let items = StripItem.items(strip: [chat("a"), chat("b")], open: chat("z"))
        #expect(items.map(\.chat.title) == ["z", "a", "b"])
        #expect(items[0].isOpen && items[0].shortcut == nil)
        #expect(items[1].shortcut == "⌘1")
    }

    @Test func withoutAnOpenChatNothingIsACapsule() {
        let items = StripItem.items(strip: [chat("a"), chat("b")], open: nil)
        #expect(items.map(\.chat.title) == ["a", "b"])
        #expect(items.allSatisfy { !$0.isOpen })
    }

    @Test func openChatBeyondTheStripsCapStillLeads() {
        let state = freshState()
        let chats = (1...15).map { chat("r\($0)", jid: "\($0)@c.us") }
        state.applyChatList(chats, current: "r15", currentID: "15@c.us", loggedIn: true)
        #expect(!state.stripChats.contains { $0.title == "r15" })
        #expect(state.stripItems.first?.chat == chats[14])
        #expect(state.stripItems.count == state.stripChats.count + 1)
    }

    @Test func openChatMissingFromTheListKeepsItsTitle() {
        let state = freshState()
        state.applyChatList([chat("a")], current: "Archived", currentID: "9@c.us", loggedIn: true)
        #expect(state.openChat?.title == "Archived")
        #expect(state.openChat?.key == "9@c.us")
        state.applyChatList([chat("a")], current: nil, loggedIn: true)
        #expect(state.openChat == nil)
    }

    @Test func openChatWithoutAReadableIDIsNotDrawnTwice() {
        let state = freshState()
        state.applyChatList([chat("Ali", jid: "1@c.us"), chat("b")], current: "Ali", currentID: nil, loggedIn: true)
        #expect(state.stripItems.map(\.id) == ["1@c.us", "b"])
        // Two chats of that name: no telling which one it is.
        state.applyChatList([chat("Eve", jid: "2@c.us"), chat("Eve", jid: "3@c.us")], current: "Eve", currentID: nil,
                            loggedIn: true)
        #expect(state.stripItems.map(\.id) == ["Eve", "2@c.us", "3@c.us"])
    }

    @Test func otherChatsFadeOnlyAsFarAsTheStripIsScrolled() {
        // Travelling across the capsule on a switch, nothing scrolled.
        #expect(StripScroll.opacity(x: 10, scrolled: 0, capsuleEnd: 200) == 1)
        #expect(StripScroll.opacity(x: 208, scrolled: 300, capsuleEnd: 200) == 1)
        #expect(StripScroll.opacity(x: 150, scrolled: 300, capsuleEnd: 200) == 0)
        #expect(StripScroll.opacity(x: -40, scrolled: 300, capsuleEnd: nil) == 1)
        #expect(StripScroll.pinOffset(scrolled: 120) == 120)
        #expect(StripScroll.pinOffset(scrolled: -20) == -20) // pulled past the start, it stays on its glass
    }

    // MARK: Opening a chat

    private func stateWithTwoChats() -> AppState {
        let state = freshState()
        state.applyChatList([chat("A", jid: "a"), chat("B", jid: "b")], current: "A", currentID: "a", loggedIn: true)
        state.messagesChat = "A"
        return state
    }

    private func list(_ state: AppState, open title: String, id: String) {
        state.applyChatList(state.chats, current: title, currentID: id, loggedIn: true)
    }

    @Test func theStripShowsAPickedChatBeforeWhatsAppHasOpenedIt() {
        let state = stateWithTwoChats()
        #expect(state.chatReady)
        let opening = state.beginOpening(title: "B", key: "b")
        #expect(state.stripItems.first?.chat.title == "B" && state.current == "A")
        #expect(!state.chatReady) // nothing can be sent to A under B's name
        list(state, open: "A", id: "a") // an update from before the switch
        #expect(state.stripItems.first?.chat.title == "B")
        state.finishOpening(opening, ok: true)
        #expect(state.opening != nil && !state.chatReady)
        list(state, open: "B", id: "b")
        #expect(state.opening == nil && state.stripItems.first?.chat.title == "B")
        state.messagesChat = "B"
        #expect(state.chatReady)
    }

    @Test func aFailedOpenGoesBackToTheOpenChat() {
        let state = stateWithTwoChats()
        state.finishOpening(state.beginOpening(title: "B", key: "b"), ok: false)
        #expect(state.stripItems.first?.chat.title == "A" && state.chatReady)
    }

    @Test func onlyTheLastPickedChatCounts() {
        let state = stateWithTwoChats()
        let first = state.beginOpening(title: "B", key: "b")
        let second = state.beginOpening(title: "A", key: "a")
        state.finishOpening(first, ok: false)
        #expect(state.opening == second)
        list(state, open: "B", id: "b")
        #expect(state.stripItems.first?.chat.title == "A" && !state.chatReady)
        state.finishOpening(second, ok: true)
        #expect(!state.chatReady)
        list(state, open: "A", id: "a")
        #expect(state.opening == nil && state.chatReady)
    }

    @Test func aChatOpenedByItsIDIsReadyUnderItsNewName() {
        let state = stateWithTwoChats()
        state.finishOpening(state.beginOpening(title: "Old name", key: "b"), ok: true)
        list(state, open: "B", id: "b")
        #expect(state.opening == nil)
    }

    @Test func aLateStateNeverBringsTheOldChatBack() {
        let state = stateWithTwoChats()
        let opening = state.beginOpening(title: "B", key: "other-id")
        state.finishOpening(opening, ok: true)
        state.loosenOpening(opening)
        list(state, open: "A", id: "a")
        #expect(state.stripItems.first?.chat.title == "B" && !state.chatReady)
        list(state, open: "B", id: "b") // the page knows it by another ID
        #expect(state.opening == nil)
    }

    @Test func pickingTheSameChatAgainIsANewOpening() {
        let state = stateWithTwoChats()
        let first = state.beginOpening(title: "B", key: "b")
        let second = state.beginOpening(title: "B", key: "b")
        state.finishOpening(first, ok: false) // its time ran out
        #expect(state.opening == second)
    }

    // MARK: List geometry under the strip and the controls

    private func geometry(offset: CGFloat, content: CGFloat) -> ScrollGeometry {
        ScrollGeometry(contentOffset: CGPoint(x: 0, y: offset), contentSize: CGSize(width: 420, height: content),
                       contentInsets: EdgeInsets(top: 78, leading: 0, bottom: 50, trailing: 0),
                       containerSize: CGSize(width: 420, height: 592))
    }

    @Test func distancesCountFromTheOpenPartOfTheList() {
        // Values read from the running app at both ends of a long chat.
        #expect(geometry(offset: -78, content: 9274).distanceFromStart == 0)
        #expect(geometry(offset: 8604, content: 9274).distanceToEnd == 0)
        #expect(geometry(offset: 7644, content: 9274).distanceToEnd == 960)
    }
}

struct EndLandingTests {
    private func metrics(_ height: CGFloat, _ distance: CGFloat, open: CGFloat = 592) -> EndLanding.Metrics {
        .init(height: height, openHeight: open, distanceToEnd: distance)
    }

    @Test func asksAgainWhenTheFirstScrollLandedShort() {
        var landing = EndLanding()
        let short = metrics(197, 0), long = metrics(9274, 9000), landedShort = metrics(9274, 8552)
        let needed1 = landing.needsScroll(old: short, new: long)
        #expect(needed1)
        let needed2 = landing.needsScroll(old: long, new: landedShort)
        #expect(needed2)
        let needed3 = landing.needsScroll(old: landedShort, new: metrics(9274, 10))
        #expect(!needed3)
        #expect(landing.active)
    }

    @Test func givesUpAfterAFewTries() {
        var landing = EndLanding()
        var old = metrics(197, 0), scrolls = 0
        for step in 0..<20 {
            let new = metrics(9274, 9000 - CGFloat(step))
            if landing.needsScroll(old: old, new: new) { scrolls += 1 }
            old = new
        }
        #expect(scrolls == EndLanding.maxTries)
        #expect(!landing.active)
    }

    @Test func aMoveWithoutAResizeIsTheUsers() {
        var landing = EndLanding()
        let needed4 = landing.needsScroll(old: metrics(9274, 0), new: metrics(9274, 300))
        #expect(!needed4)
        #expect(!landing.active)
        let needed5 = landing.needsScroll(old: metrics(9274, 300), new: metrics(9800, 826))
        #expect(!needed5)
    }

    @Test func aCardThatTakesRoomKeepsTheNewestMessage() {
        var landing = EndLanding()
        let needed6 = landing.needsScroll(old: metrics(9274, 0), new: metrics(9274, 120, open: 472))
        #expect(needed6)
        landing.stop()
        let needed7 = landing.needsScroll(old: metrics(9274, 0), new: metrics(9274, 120, open: 472))
        #expect(!needed7)
    }

    @Test func aBannersLateInsetAsksAgain() {
        var landing = EndLanding()
        let before = EndLanding.Metrics(height: 9274, openHeight: 592, topInset: 78, distanceToEnd: 0)
        let smaller = EndLanding.Metrics(height: 9274, openHeight: 506, topInset: 78, distanceToEnd: 86)
        let inset = EndLanding.Metrics(height: 9274, openHeight: 506, topInset: 164, distanceToEnd: 86)
        let first = landing.needsScroll(old: before, new: smaller)
        let second = landing.needsScroll(old: smaller, new: inset)
        #expect(first && second)
    }

    @Test func aLeavingBannerDoesNotLeaveAGap() {
        var landing = EndLanding()
        let banner = EndLanding.Metrics(height: 9274, openHeight: 506, topInset: 164, distanceToEnd: 0)
        let left = EndLanding.Metrics(height: 9274, openHeight: 592, topInset: 164, distanceToEnd: -86)
        let long = landing.needsScroll(old: banner, new: left)
        // A chat shorter than the list always ends above it.
        let short = landing.needsScroll(old: metrics(190, 0, open: 190), new: metrics(190, -42, open: 232))
        #expect(long && !short)
    }

    @Test func aMoveAfterTheLayoutSettledIsTheUsersToo() {
        var landing = EndLanding()
        let landed = landing.needsScroll(old: metrics(197, 0), new: metrics(9274, 0), now: 100)
        let pulled = landing.needsScroll(old: metrics(9274, 0), new: metrics(9274, 400), now: 101)
        #expect(!landed && !pulled && !landing.active)
    }
}
