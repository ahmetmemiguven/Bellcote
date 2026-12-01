import Carbon.HIToolbox
import Foundation
import Testing
@testable import Bellcote

struct KeyboardNavTests {
    private func strip(_ n: Int) -> [ChatSummary] {
        (1...n).map { ChatSummary(title: "c\($0)", avatar: "", pinned: false, unread: 0) }
    }

    @Test func escapeClosesViewerFirst() {
        #expect(KeyboardNav.escapeAction(searchActive: true, replyActive: true, viewerOpen: true) == .closeViewer)
        #expect(KeyboardNav.escapeAction(searchActive: false, replyActive: false, viewerOpen: true) == .closeViewer)
        #expect(KeyboardNav.escapeAction(searchActive: false, replyActive: false, viewerOpen: false) == .closePopover)
    }

    @Test func escapeCancelsPendingLinkBeforeSendAndReply() {
        #expect(KeyboardNav.escapeAction(searchActive: false, replyActive: true, sendPending: true,
                                         linkPending: true) == .cancelLink)
        #expect(KeyboardNav.escapeAction(searchActive: false, viewerOpen: true, linkPending: true) == .closeViewer)
    }

    @Test func digitPicksNthStripChat() {
        let chats = strip(12)
        #expect(KeyboardNav.chat(forDigit: 1, in: chats)?.title == "c1")
        #expect(KeyboardNav.chat(forDigit: 9, in: chats)?.title == "c9")
    }

    @Test func digitOutsideStripOrRangeIsIgnored() {
        #expect(KeyboardNav.chat(forDigit: 4, in: strip(3)) == nil)
        #expect(KeyboardNav.chat(forDigit: 0, in: strip(12)) == nil)
        #expect(KeyboardNav.chat(forDigit: 10, in: strip(12)) == nil)
        #expect(KeyboardNav.chat(forDigit: 1, in: []) == nil)
    }

    @Test func onlyFirstNineBubblesGetAShortcut() {
        #expect(KeyboardNav.shortcutLabel(forIndex: 0) == "⌘1")
        #expect(KeyboardNav.shortcutLabel(forIndex: 8) == "⌘9")
        #expect(KeyboardNav.shortcutLabel(forIndex: 9) == nil)
        #expect(KeyboardNav.shortcutLabel(forIndex: -1) == nil)
    }

    @Test func escapeClosesSearchBeforePopover() {
        #expect(KeyboardNav.escapeAction(searchActive: true) == .exitSearch)
        #expect(KeyboardNav.escapeAction(searchActive: false) == .closePopover)
        #expect(KeyboardNav.escapeAction(searchActive: false, replyActive: true) == .cancelReply)
        #expect(KeyboardNav.escapeAction(searchActive: true, replyActive: true) == .exitSearch)
        // The send confirmation card comes before a reply and before closing the popover.
        #expect(KeyboardNav.escapeAction(searchActive: false, replyActive: true, sendPending: true) == .cancelSend)
        #expect(KeyboardNav.escapeAction(searchActive: false, sendPending: true) == .cancelSend)
        #expect(KeyboardNav.escapeAction(searchActive: false, viewerOpen: true, sendPending: true) == .closeViewer)
    }

    @Test func shortcutsMatchCarbonCodes() {
        let w = GlobalShortcut.controlOptionW
        #expect(w.keyCode == UInt32(kVK_ANSI_W))
        #expect(w.carbonModifiers == UInt32(controlKey | optionKey))
        #expect(GlobalShortcut.controlOptionCommandW.carbonModifiers == UInt32(controlKey | optionKey | cmdKey))
        #expect(GlobalShortcut.controlOptionB.keyCode == UInt32(kVK_ANSI_B))
        #expect(GlobalShortcut.off.keyCode == nil)
        #expect(GlobalShortcut.default == .controlOptionW)
    }

    @MainActor @Test func shortcutChoiceIsPersisted() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        #expect(AppState(defaults: defaults).globalShortcut == .controlOptionW)
        let state = AppState(defaults: defaults)
        state.globalShortcut = .off
        #expect(AppState(defaults: defaults).globalShortcut == .off)
    }
}
