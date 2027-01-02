import Foundation

/// One chat drawn in the strip.
struct StripItem: Identifiable, Equatable {
    let chat: ChatSummary
    /// The open chat is drawn as the capsule that is also the chat's header.
    let isOpen: Bool
    /// "⌘1" … "⌘9". It follows the strip's own order, so opening another chat doesn't change it.
    let shortcut: String?

    var id: String { chat.id }

    /// The open chat first, also when it isn't in the strip (opened from search); the rest keep their order.
    static func items(strip: [ChatSummary], open: ChatSummary?) -> [StripItem] {
        var items = strip.enumerated().map { index, chat in
            StripItem(chat: chat, isOpen: chat.key == open?.key, shortcut: KeyboardNav.shortcutLabel(forIndex: index))
        }
        guard let open else { return items }
        if let index = items.firstIndex(where: \.isOpen) {
            items.insert(items.remove(at: index), at: 0)
        } else {
            items.insert(StripItem(chat: open, isOpen: true, shortcut: nil), at: 0)
        }
        return items
    }
}

extension AppState {
    /// The open chat as the strip draws it. While its ID can't be read, a chat with that name that is the only
    /// one is it. Without a row (not in the chat list, or several chats share the name) it has only its title.
    var openChat: ChatSummary? {
        guard let current = opening?.title ?? current else { return nil }
        let key = opening?.key ?? currentKey ?? current
        if let chat = chats.first(where: { $0.key == key }) { return chat }
        let named = chats.filter { $0.title == current }
        if key == current, named.count == 1 { return named[0] }
        return ChatSummary(title: current, avatar: "", pinned: false, unread: 0, jid: key == current ? "" : key)
    }

    /// The typing status under the name in the header.
    var openChatTyping: TypingStatus? { opening.map { typing[$0.key] } ?? currentTyping }

    var stripItems: [StripItem] { StripItem.items(strip: stripChats, open: openChat) }
}
