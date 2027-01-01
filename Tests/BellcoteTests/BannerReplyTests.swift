import Foundation
import Testing
@testable import Bellcote

@MainActor
struct BannerReplyTests {
    private let reply = BannerReply(key: "1@c.us", title: "Alex", text: "On my way")

    private func makeState(_ chats: [(title: String, jid: String)] = [("Alex", "1@c.us"), ("Alex", "2@c.us")]) -> AppState {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        state.chats = chats.map { ChatSummary(title: $0.title, avatar: "", pinned: false, unread: 0, jid: $0.jid) }
        return state
    }

    private func show(_ title: String, _ key: String, in state: AppState) {
        state.current = title
        state.currentKey = key
        state.messagesChat = title
    }

    /// Runs with a clock that moves on with each sleep, so a timeout takes no real time.
    private func run(_ reply: BannerReply, _ state: AppState, isLive: @escaping () -> Bool = { true },
                     open: @escaping () -> Bool) async -> (sent: Bool, texts: [String], opens: Int) {
        var texts: [String] = []
        var opens = 0
        var time = Date(timeIntervalSince1970: 0)
        let sent = await reply.run(state: state, actions: .init(
            isLive: isLive,
            openChat: { opens += 1; return open() },
            send: { text, title in texts.append("\(title): \(text)"); return true },
            sleep: { time += 0.2 },
            now: { time }))
        return (sent, texts, opens)
    }

    @Test func opensTheChatThenSends() async {
        let state = makeState()
        let result = await run(reply, state) { show("Alex", "1@c.us", in: state); return true }
        #expect(result.sent)
        #expect(result.texts == ["Alex: On my way"])
        #expect(result.opens == 1)
    }

    @Test func neverSendsToAnotherChatWithTheSameName() async {
        let state = makeState()
        let result = await run(reply, state) { show("Alex", "2@c.us", in: state); return true }
        #expect(!result.sent)
        #expect(result.texts.isEmpty)
        #expect(result.opens == BannerReply.maxOpens)
    }

    @Test func waitsForThePageToComeBack() async {
        let state = makeState()
        var checks = 0
        let result = await run(reply, state, isLive: { checks += 1; return checks > 20 }) {
            show("Alex", "1@c.us", in: state); return true
        }
        #expect(result.sent)
        #expect(result.opens == 1)
    }

    @Test func givesUpWhenThePageStaysAway() async {
        let result = await run(reply, makeState(), isLive: { false }) { true }
        #expect(!result.sent)
        #expect(result.opens == 0)
    }

    @Test func nothingIsSentWhileLocked() async {
        let state = makeState()
        show("Alex", "1@c.us", in: state)
        state.access = .ended
        let result = await run(reply, state) { true }
        #expect(!result.sent)
        #expect(result.texts.isEmpty)
    }

    /// The state can still name this chat while the page shows another one of the same name.
    @Test func asksThePageEvenWhenTheChatSeemsOpen() async {
        let state = makeState()
        show("Alex", "1@c.us", in: state)
        let result = await run(reply, state) { true }
        #expect(result.sent)
        #expect(result.opens == 1)
    }

    @Test func stopsWhenThePopoverIsClosed() async {
        let state = makeState()
        var opens = 0
        let sent = await reply.run(state: state, actions: .init(
            isLive: { true }, isAbandoned: { opens > 0 },
            openChat: { opens += 1; show("Alex", "1@c.us", in: state); return true },
            send: { _, _ in true }, sleep: {}))
        #expect(!sent)
    }

    @Test func anUnsentReplyIsKeptAfterTheDraft() {
        let state = makeState()
        reply.keepAsDraft(in: state)
        #expect(state.draft(for: "1@c.us") == "On my way")
        state.setDraft("Hi", for: "1@c.us")
        reply.keepAsDraft(in: state)
        #expect(state.draft(for: "1@c.us") == "Hi\nOn my way")
    }
}
