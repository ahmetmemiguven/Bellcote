import Foundation

/// Sends a reply typed in a Notification Center banner. WhatsApp Web takes text only in the open chat of a
/// focused window, so the popover opens on that chat first. Nothing is sent until exactly that chat is open:
/// the page falls back to a chat's name when it can't find its ID, and two chats can share a name. The page
/// checks the ID once more while sending (`guardChat`), because `AppState.currentKey` can lag behind it.
@MainActor struct BannerReply {
    /// The chat's WhatsApp ID.
    let key: String
    let title: String
    let text: String

    struct Actions {
        /// The window has the keyboard and WhatsApp Web shows its chat list.
        var isLive: () -> Bool
        /// The popover was closed meanwhile, so the reply no longer has a window to go through.
        var isAbandoned: () -> Bool = { false }
        var openChat: () async -> Bool
        var send: (_ text: String, _ title: String) async -> Bool
        var sleep: () async -> Void = { try? await Task.sleep(for: .milliseconds(200)) }
        var now: () -> Date = { .now }
    }

    /// A page rebuilt after the screen-off pause needs a while to sign in again.
    static let timeout: TimeInterval = 30
    static let maxOpens = 3

    func isOpen(in state: AppState) -> Bool { state.chatReady && state.currentKey == key }

    /// True once the reply was sent.
    func run(state: AppState, actions: Actions) async -> Bool {
        let deadline = actions.now().addingTimeInterval(Self.timeout)
        var opens = 0
        while actions.now() < deadline, state.accessPolicy.allowsChatActions, !actions.isAbandoned() {
            if actions.isLive() {
                guard opens < Self.maxOpens else { return false }
                opens += 1
                // Always asked, also when the state already names this chat: the page knows better.
                if await actions.openChat() {
                    // The chat's messages arrive a moment after it opens.
                    for _ in 0..<15 where !isOpen(in: state) { await actions.sleep() }
                    if isOpen(in: state), !actions.isAbandoned(), let current = state.current {
                        return await actions.send(text, current)
                    }
                }
            }
            await actions.sleep()
        }
        return false
    }

    /// Keeps an unsent reply in the chat's compose box, after anything already typed there.
    func keepAsDraft(in state: AppState) {
        let draft = state.draft(for: key)
        state.setDraft(draft.isEmpty ? text : draft + "\n" + text, for: key)
    }
}
