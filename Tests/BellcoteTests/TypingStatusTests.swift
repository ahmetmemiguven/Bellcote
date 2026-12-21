import AppKit
import Foundation
import JavaScriptCore
import Testing
@testable import Bellcote

@MainActor
struct TypingStatusTests {
    private func parse(_ text: String) throws -> [String: String]? {
        let ctx = try #require(JSContext())
        ctx.evaluateScript(Bridge.typingParser)
        let result = ctx.objectForKeyedSubscript("parseTyping")?.call(withArguments: [text])
        #expect(ctx.exception == nil)
        guard let result, !result.isNull else { return nil }
        return result.toDictionary() as? [String: String]
    }

    @Test(arguments: [
        ("typing…", "typing", ""), ("typing...", "typing", ""), ("yaz\u{131}yor...", "typing", ""),
        ("recording audio…", "recording", ""), ("ses kaydediyor...", "recording", ""), ("ses kaydediliyor...", "recording", ""),
        ("Ali is typing…", "typing", "Ali"), ("Ali Veli yaz\u{131}yor…", "typing", "Ali Veli"),
        ("No:95 yaz\u{131}yor…", "typing", "No:95"), ("3 people are typing…", "typing", "3 people"),
        ("~ Ali: yaz\u{131}yor…", "typing", "~ Ali"), ("\u{200E}Ali is recording audio…", "recording", "Ali"),
    ])
    func typingLinesAreRead(text: String, kind: String, who: String) throws {
        #expect(try parse(text) == ["kind": kind, "who": who])
    }

    @Test(arguments: ["", "typing", "I am typing a letter", "typing… wait", "online", "last seen today at 10:00",
                      "Ali, Ay\u{15F}e, Veli", String(repeating: "a", count: 200) + " is typing…"])
    func otherLinesAreNot(text: String) throws {
        #expect(try parse(text) == nil)
    }

    @Test func bridgeMessageIsParsedAndBadEntriesAreSkipped() {
        let parsed = TypingStatus.parse(["chats": [
            ["key": "a@c.us", "kind": "typing", "who": ""],
            ["key": "g@g.us", "kind": "recording", "who": "Ali"],
            ["key": "", "kind": "typing"], ["key": "x", "kind": "dancing"], ["kind": "typing"],
        ]])
        #expect(parsed == ["a@c.us": TypingStatus(kind: .typing), "g@g.us": TypingStatus(kind: .recording, who: "Ali")])
        #expect(TypingStatus.parse([:]).isEmpty)
    }

    @Test func labelsNameTheSenderOnlyInGroups() {
        #expect(TypingStatus(kind: .typing).label == "typing…")
        #expect(TypingStatus(kind: .recording, who: "Ali").label == "Ali: recording audio…")
        #expect(TypingStatus(kind: .typing, who: "3 people").label == "3 people: typing…")
    }

    private func state() -> AppState {
        let s = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        s.applyChatList([ChatSummary(title: "Ali", avatar: "", pinned: false, unread: 0, jid: "a@c.us")],
                        current: "Ali", currentID: "a@c.us", loggedIn: true)
        return s
    }

    @Test func openChatIsFoundByIDOrTitle() {
        let s = state()
        s.applyTyping(["a@c.us": TypingStatus(kind: .typing)])
        #expect(s.currentTyping?.kind == .typing)
        s.applyTyping(["Ali": TypingStatus(kind: .recording)])
        #expect(s.currentTyping?.kind == .recording)
        s.applyTyping(["b@c.us": TypingStatus(kind: .typing)])
        #expect(s.currentTyping == nil)
    }

    @Test func clearedOnLogoutAndOnTheQRScreen() {
        let s = state()
        s.applyTyping(["a@c.us": TypingStatus(kind: .typing)])
        s.setLoggedIn(false)
        #expect(s.typing.isEmpty)
        s.applyTyping(["a@c.us": TypingStatus(kind: .typing)])
        s.setShowsQR(true)
        #expect(s.typing.isEmpty)
    }

    @Test func expiresWhenTheBridgeGoesQuiet() async throws {
        let s = state()
        s.applyTyping(["a@c.us": TypingStatus(kind: .typing)], lifetime: .milliseconds(20))
        #expect(!s.typing.isEmpty)
        for _ in 0..<100 where !s.typing.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(s.typing.isEmpty)
    }

    @Test func bubbleValueSaysTyping() {
        let chat = ChatSummary(title: "Ali", avatar: "", pinned: false, unread: 1)
        #expect(AccessibilityText.bubbleValue(chat, shortcut: nil, typing: TypingStatus(kind: .typing)).hasPrefix("typing…, "))
    }

    /// AppKit sends these selectors to a tracking area's owner; a missing one raises an exception.
    @Test func hoverHandlerAnswersTrackingAreaMessages() {
        let handler = StatusHoverHandler()
        for name in ["mouseEntered:", "mouseMoved:", "mouseExited:"] {
            #expect(handler.responds(to: NSSelectorFromString(name)), "\(name)")
        }
    }
}
