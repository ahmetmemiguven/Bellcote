import Foundation
import Testing
@testable import Bellcote

struct SelectorHealthTests {
    private func report(loggedIn: Bool = true, chatOpen: Bool = true, chat: String = "a@c.us",
                        chatList: Bool = true, messageList: Bool = true, composer: Bool = true) -> HealthReport {
        HealthReport(loggedIn: loggedIn, chatOpen: chatOpen, chat: chat,
                     chatList: chatList, messageList: messageList, composer: composer)
    }

    private func record(_ r: HealthReport, times: Int, into h: inout SelectorHealth) {
        for _ in 0..<times { h.record(r) }
    }

    @Test func healthyPageIsNotBroken() {
        var h = SelectorHealth()
        record(report(), times: 20, into: &h)
        #expect(!h.isBroken)
    }

    @Test func chatListBreaksOnlyAtThreshold() {
        var h = SelectorHealth()
        record(report(chatList: false), times: SelectorHealth.threshold - 1, into: &h)
        #expect(!h.isBroken)
        h.record(report(chatList: false))
        #expect(h.brokenParts == [.chatList])
    }

    @Test func singleSightingRecoversImmediately() {
        var h = SelectorHealth()
        record(report(chatList: false), times: 10, into: &h)
        #expect(h.isBroken)
        h.record(report())
        #expect(!h.isBroken)
        h.record(report(chatList: false))
        #expect(!h.isBroken)
    }

    @Test func intermittentMissesDoNotBreak() {
        var h = SelectorHealth()
        for _ in 0..<10 {
            record(report(chatList: false), times: SelectorHealth.threshold - 1, into: &h)
            h.record(report())
        }
        #expect(!h.isBroken)
    }

    @Test func loggedOutPageCountsNothingAndResets() {
        var h = SelectorHealth()
        record(report(chatList: false), times: 10, into: &h)
        #expect(h.isBroken)
        h.record(report(loggedIn: false, chatList: false, messageList: false, composer: false))
        #expect(!h.isBroken)
        record(report(loggedIn: false, chatList: false, messageList: false, composer: false), times: 20, into: &h)
        #expect(!h.isBroken)
    }

    @Test func chatPartsAreIgnoredWithoutAnOpenChat() {
        var h = SelectorHealth()
        record(report(chatOpen: false, chat: "", messageList: false, composer: false), times: 20, into: &h)
        #expect(!h.isBroken)
    }

    /// In a group where only admins can write, the compose box really is missing, so one chat is not enough.
    @Test func composerMissingInOneChatIsNotAChange() {
        var h = SelectorHealth()
        record(report(chat: "admins-only@g.us", composer: false), times: 30, into: &h)
        #expect(!h.isBroken)
    }

    @Test func composerMissingInTwoChatsIsAChange() {
        var h = SelectorHealth()
        record(report(chat: "a@c.us", composer: false), times: 2, into: &h)
        record(report(chat: "b@c.us", composer: false), times: 1, into: &h)
        #expect(!h.isBroken) // b only once: it can be missing for a moment while chats switch
        h.record(report(chat: "b@c.us", composer: false))
        #expect(h.brokenParts == [.composer])
    }

    @Test func messageListAndComposerCanBreakTogether() {
        var h = SelectorHealth()
        for chat in ["a", "b"] {
            record(report(chat: chat, messageList: false, composer: false), times: 2, into: &h)
        }
        #expect(h.brokenParts == [.messageList, .composer])
        h.record(report(chat: "c", messageList: true, composer: false))
        #expect(h.brokenParts == [.composer])
    }

    @Test func resetClearsEverything() {
        var h = SelectorHealth()
        record(report(chatList: false), times: 10, into: &h)
        h.reset()
        #expect(h == SelectorHealth())
    }

    @Test func reportParsesBridgeMessage() {
        let dict: [String: Any] = ["type": "health", "loggedIn": true, "chatOpen": true, "chat": "x@c.us",
                                   "chatList": false, "messageList": true, "composer": true]
        #expect(HealthReport(dict) == report(chat: "x@c.us", chatList: false))
        #expect(HealthReport(["type": "state", "loggedIn": true]) == nil)
        #expect(HealthReport(["type": "health", "loggedIn": true]) == nil)
    }

    @Test func issueURLNamesOnlyPartsAndVersions() throws {
        let url = SelectorHealth.issueURL(parts: [.chatList, .composer], appVersion: "1.2", osVersion: "26.1")
        let c = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(c.host == "github.com")
        #expect(c.path == "/ahmetmemiguven/Bellcote/issues/new")
        let title = c.queryItems?.first(where: { $0.name == "title" })?.value ?? ""
        let body = c.queryItems?.first(where: { $0.name == "body" })?.value ?? ""
        #expect(title.contains("chatList, composer"))
        #expect(body.contains("Bellcote: 1.2") && body.contains("macOS: 26.1"))
    }

    @Test func tooltipListsMissingParts() {
        let text = WebChangedBanner.tooltip(parts: [.messageList, .composer])
        #expect(text.hasPrefix(WebChangedBanner.headline))
        #expect(text.contains("messages, message box"))
    }
}

@MainActor
struct AppStateHealthTests {
    @Test func appStatePublishesBrokenPartsAndResets() {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let bad = HealthReport(loggedIn: true, chatOpen: false, chatList: false, messageList: false, composer: false)
        for _ in 0..<SelectorHealth.threshold { state.applyHealth(bad) }
        #expect(state.webChanged)
        #expect(state.webChangedParts == [.chatList])
        state.resetHealth()
        #expect(!state.webChanged)
        state.applyHealth(bad)
        #expect(!state.webChanged)
    }
}
