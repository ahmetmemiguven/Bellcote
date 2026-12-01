import CoreGraphics
import Testing
@testable import Bellcote

struct PopoverHeightTests {
    private func input(loggedIn: Bool = true, chatsLoaded: Bool = true, searchActive: Bool = false,
                       chatReady: Bool = true, chrome: CGFloat = 150,
                       content: CGFloat? = 300) -> PopoverHeight.Input {
        PopoverHeight.Input(loggedIn: loggedIn, chatsLoaded: chatsLoaded, searchActive: searchActive,
                            chatReady: chatReady, chromeHeight: chrome, contentHeight: content)
    }

    @Test func loginUsesMax() {
        #expect(PopoverHeight.next(current: 400, input: input(loggedIn: false, content: nil)) == 720)
    }

    @Test func loadingChatsUsesMax() {
        #expect(PopoverHeight.next(current: 400, input: input(chatsLoaded: false, content: nil)) == 720)
    }

    @Test func loginAtMaxKeepsHeight() {
        #expect(PopoverHeight.next(current: 720, input: input(loggedIn: false, content: nil)) == nil)
        #expect(PopoverHeight.next(current: 715, input: input(loggedIn: false, content: nil)) == nil)
    }

    @Test func loadingAtMaxKeepsHeight() {
        #expect(PopoverHeight.next(current: 720, input: input(chatsLoaded: false, content: nil)) == nil)
    }

    @Test func thresholdBoundaryResizes() {
        // 150 + 358 = 508; 8 off from 500 → resizes.
        #expect(PopoverHeight.next(current: 500, input: input(content: 358)) == 508)
    }

    @Test func searchMidRange() {
        let value = PopoverHeight.next(current: 360,
                                       input: input(searchActive: true, chatReady: false, content: 300))
        #expect(value == 450)
    }

    @Test func clampsToRange() {
        #expect(PopoverHeight.next(current: 500, input: input(content: 50)) == 360)
        #expect(PopoverHeight.next(current: 500, input: input(content: 900)) == 720)
    }

    @Test func smallChangeDoesNotResize() {
        // 150 + 355 = 505; 5 off from 500, under 8 → no resize.
        #expect(PopoverHeight.next(current: 500, input: input(content: 355)) == nil)
    }

    @Test func holdsHeightWhileSwitchingChats() {
        #expect(PopoverHeight.next(current: 500, input: input(chatReady: false, content: 50)) == nil)
    }

    @Test func searchUsesResultsHeightEvenWithoutChat() {
        let value = PopoverHeight.next(current: 500,
                                       input: input(searchActive: true, chatReady: false, content: 100))
        #expect(value == 360)
    }
}
