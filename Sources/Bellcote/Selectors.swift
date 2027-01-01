import Foundation

/// Everything the injected script (Bridge.swift) looks for on WhatsApp Web, in one table. WhatsApp
/// Web changes its markup without notice; this is the place to look when something breaks.
/// Selectors are tried in order: the first is the main one, the rest are known fallbacks. In the script
/// `qk(key)` returns the first match, `qak(key)` all matches of the first selector that finds any.
/// "Live" means seen on the signed-in page: in Turkish in 2026-11, in English in 2026-12. "Script" means read
/// in WhatsApp Web's own scripts, not seen on screen. Attribute reads, the compact-view CSS (`fitCSS`) and word lists
/// are intentionally left out.
struct SelectorEntry: Equatable {
    let key: String
    let purpose: String
    let candidates: [String]
}

enum Selectors {
    static let all: [SelectorEntry] = [
        // MARK: Page skeleton
        SelectorEntry(key: "sidePanel",
                      purpose: "Left panel. Its presence means the session is signed in (chat screen).",
                      candidates: ["#side"]),
        SelectorEntry(key: "mainPanel",
                      purpose: "Open chat panel on the right; absent when no chat is open.",
                      candidates: ["#main"]),
        SelectorEntry(key: "qrCode",
                      purpose: "QR code on the sign-in screen (tells it apart from the startup screen).",
                      candidates: ["[data-ref]", "canvas[aria-label]"]),
        SelectorEntry(key: "startupProgress",
                      purpose: "Progress bar on the startup screen; percent is read from value/max or aria-valuenow.",
                      // Live (2026-12): a <progress> with max 100.
                      candidates: ["progress", "[role=\"progressbar\"]"]),

        // MARK: Chat list
        SelectorEntry(key: "chatPane",
                      purpose: "Scroll box of the chat list; shows the results while searching.",
                      candidates: ["#pane-side",
                                   // The list grid's label. Live (2026-12): "Chat list".
                                   "[role=\"grid\"][aria-label=\"Sohbet listesi\"]", // l10n:dom
                                   "[role=\"grid\"][aria-label=\"Chat list\"]"]),
        SelectorEntry(key: "chatRow",
                      purpose: "A row in the chat list (inside chatPane). The list is virtualized.",
                      candidates: ["[role=\"listitem\"]", "[role=\"row\"]"]),
        SelectorEntry(key: "rowTitle",
                      purpose: "Chat name in the row; the name is in the title attribute.",
                      candidates: ["span[title]"]),
        SelectorEntry(key: "rowPinned",
                      purpose: "Pin icon in the row (pinned chat).",
                      candidates: ["[data-icon^=\"pinned\"]"]),
        SelectorEntry(key: "rowUnread",
                      purpose: "Unread badge in the row; the count is in aria-label (EN / TR). The fallback, from WhatsApp Web's own script, holds it as text in any language.",
                      candidates: ["[aria-label*=\"unread\" i], [aria-label*=\"okunmamış\" i]", // l10n:dom
                                   "[data-testid=\"icon-unread-count\"]"]),
        SelectorEntry(key: "rowSelected",
                      purpose: "Selected marker inside the row (the row itself may carry aria-selected too).",
                      candidates: ["[aria-selected=\"true\"]"]),
        SelectorEntry(key: "rowSecondary",
                      purpose: "Second line of a row: the last message, or \"typing…\" (live).",
                      candidates: ["[data-testid=\"cell-frame-secondary\"]"]),
        SelectorEntry(key: "rowLastMessage",
                      purpose: "Last message inside rowSecondary (live). It is absent while someone types, which tells \"typing…\" from a message with that text (live).",
                      candidates: ["[data-testid=\"last-msg-status\"]"]),
        SelectorEntry(key: "avatarImage",
                      purpose: "Profile photo in the row.",
                      candidates: ["img"]),

        // MARK: Open chat header
        SelectorEntry(key: "conversationHeader",
                      purpose: "Header of the open chat (name, status).",
                      candidates: ["#main header", "#main [data-testid=\"conversation-header\"]"]),
        SelectorEntry(key: "headerName",
                      purpose: "Chat name in the header (inside conversationHeader).",
                      candidates: ["span[dir=\"auto\"]"]),

        SelectorEntry(key: "headerSubtitle",
                      purpose: "Line under the name (inside conversationHeader): last seen, members or \"typing…\" (live; the typing state unverified).",
                      candidates: ["[data-testid=\"chat-subtitle\"]"]),

        // MARK: Messages
        SelectorEntry(key: "messageRow",
                      purpose: "A message or date-separator row in the open chat (inside mainPanel).",
                      candidates: ["[role=\"row\"]"]),
        SelectorEntry(key: "messageScroller",
                      purpose: "Box that scrolls the open chat's messages. Scrolling to the top makes WhatsApp load older messages (live).",
                      candidates: ["#main [data-testid=\"conversation-panel-messages\"]"]),
        SelectorEntry(key: "messageID",
                      purpose: "Element carrying data-id in the row (the message's stable ID).",
                      candidates: ["[data-id]"]),
        SelectorEntry(key: "messageContainer",
                      purpose: "Message bubble; without it the row is a system row.",
                      candidates: ["[data-testid=\"msg-container\"]",
                                   // Bubble classes of older versions; not on the live page any more (2026-12)
                                   ".message-in, .message-out"]),
        SelectorEntry(key: "messageAlbum",
                      purpose: "Album (photos sent in a row, in one bubble). The older shape has no msg-container; the newer media-album sits inside one.",
                      candidates: ["[data-testid=\"image-album\"]", "[data-testid=\"media-album\"]"]),
        // Live (2026-12): the title is the first line of the block after the icon; "Click to call back" follows it.
        SelectorEntry(key: "callTitle",
                      purpose: "Title of a call's row, e.g. \"Missed video call\". The row has no message text.",
                      candidates: ["[data-testid=\"call-log-icon-chip\"] + * > :first-child"]),
        SelectorEntry(key: "messageMeta",
                      purpose: "Time and tick area of the bubble.",
                      candidates: ["[data-testid=\"msg-meta\"]"]),
        SelectorEntry(key: "messageStatus",
                      purpose: "Tick icon (inside messageMeta); the status is in aria-label.",
                      candidates: ["[aria-label]"]),
        SelectorEntry(key: "outgoingTail",
                      purpose: "Tail of an outgoing message bubble.",
                      candidates: ["[data-icon=\"tail-out\"]"]),
        SelectorEntry(key: "prePlainText",
                      purpose: "Element carrying the send time as \"[time, date] name:\".",
                      candidates: ["[data-pre-plain-text]"]),
        SelectorEntry(key: "messageAuthor",
                      purpose: "Sender name in groups.",
                      candidates: ["[data-testid=\"author\"]"]),
        SelectorEntry(key: "messageText",
                      purpose: "Text of the message.",
                      candidates: ["[data-testid=\"selectable-text\"]",
                                   // Older text class; still on the live page (2026-12)
                                   "span.selectable-text"]),
        SelectorEntry(key: "readMore",
                      purpose: "\"Read more\" button after a long text, which the page cuts (~770 characters, then ~3000 more per click). From WhatsApp Web's own script (2026-12), not seen live.",
                      candidates: ["[data-testid=\"caption-read-more-button\"], .read-more-button"]),
        SelectorEntry(key: "quotedMessage",
                      purpose: "Replied-to (quoted) message box.",
                      candidates: ["[data-testid=\"quoted-message\"]"]),
        SelectorEntry(key: "reactionBubble",
                      purpose: "Button in the bubble's corner with the message's emoji reactions; each emoji is an <img alt>.",
                      // Live (2026-12); its aria-label reads "reaction 👍. View reactions".
                      candidates: ["[data-testid=\"reaction-bubble\"]"]),
        SelectorEntry(key: "mediaDocument",
                      purpose: "Document message icon.",
                      candidates: ["[data-icon*=\"PDF\"], [data-icon*=\"document\"], [data-icon^=\"doc\"]"]),
        SelectorEntry(key: "mediaAudio",
                      purpose: "Voice message. Live (2026-12): a data-testid=\"ptt_audio_body\" box, no audio icon or element.",
                      candidates: ["[data-testid=\"ptt_audio_body\"], [data-testid*=\"audio_body\"], [data-icon*=\"audio\"], [data-icon*=\"ptt\"], audio"]),
        SelectorEntry(key: "mediaVideo",
                      purpose: "Video message.",
                      candidates: ["video, [data-icon*=\"video\"]"]),
        SelectorEntry(key: "mediaPhoto",
                      purpose: "Photo message.",
                      candidates: ["img[src^=\"blob:\"], img[src^=\"data:image\"]"]),
        SelectorEntry(key: "mediaSticker",
                      purpose: "Sticker.",
                      candidates: ["[data-icon*=\"sticker\"]"]),

        // MARK: Compose and send
        SelectorEntry(key: "composer",
                      purpose: "Message compose box (contenteditable).",
                      candidates: ["#main footer div[contenteditable=\"true\"]",
                                   "#main div[contenteditable=\"true\"][role=\"textbox\"]"]),
        SelectorEntry(key: "sendButton",
                      purpose: "Send button or icon; without it, Enter is pressed.",
                      candidates: ["#main footer button[aria-label=\"Send\"], #main footer button[aria-label=\"Gönder\"]", // l10n:dom
                                   "#main footer [data-icon=\"send\"], #main footer [data-icon=\"wds-ic-send-filled\"]"]),
        SelectorEntry(key: "mentionItem",
                      purpose: "A member in the @ list that opens after typing @ in a group's composer (live). Clicking it inserts a mention. A space in the query closes the list.",
                      candidates: ["[data-testid=\"contact-mention-list-item\"]"]),
        SelectorEntry(key: "mentionName",
                      purpose: "Member name inside mentionItem (live).",
                      candidates: ["[data-testid=\"mention-primary\"]"]),
        SelectorEntry(key: "mentionChip",
                      purpose: "A picked mention in the composer: \"@Name\" carrying the member ID in data-app-text-template (live).",
                      candidates: ["[data-app-text-template]"]),

        // MARK: Search (live measurements are in the search section of Bridge.swift)
        SelectorEntry(key: "searchBox",
                      purpose: "Search box in the left panel (React-controlled plain <input>).",
                      candidates: ["#side input[role=\"textbox\"]",
                                   "#side input[aria-label=\"Aratın veya yeni sohbet başlatın\"], " + // l10n:dom
                                   "#side input[aria-label=\"Search or start a new chat\"]",
                                   "#side [contenteditable=\"true\"][role=\"textbox\"]"]),
        SelectorEntry(key: "listGrid",
                      purpose: "Grid inside chatPane; its aria-label tells search results from the normal list.",
                      candidates: ["[role=\"grid\"]"]),
        SelectorEntry(key: "sectionHeader",
                      purpose: "Section header in search results (Chats, Contacts, Messages…).",
                      candidates: ["h2"]),
        SelectorEntry(key: "resultTitle",
                      purpose: "Name of a search result row; the name is in the title attribute.",
                      candidates: ["[data-testid=\"cell-frame-title\"] span[title]"]),
        SelectorEntry(key: "resultSubtitle",
                      purpose: "Second line of a search result row.",
                      candidates: ["[data-testid=\"cell-frame-secondary\"]"]),
        SelectorEntry(key: "textHighlight",
                      purpose: "Highlighted match in a search result.",
                      candidates: ["[data-testid=\"text-highlight\"]"]),
        SelectorEntry(key: "messageHit",
                      purpose: "Message match row (language-independent; skipped).",
                      candidates: ["[data-testid^=\"chatlist-message-\"]"]),
        SelectorEntry(key: "selectionMarker",
                      purpose: "Element carrying aria-selected: present on chat rows, absent on contact rows.",
                      candidates: ["[aria-selected]"]),

        // MARK: Log out (live 2026-11: "Menü" button, then the "Çıkış yap" menu item)
        SelectorEntry(key: "menuButton",
                      purpose: "Button above the chat list that opens the menu holding \"Log out\" (TR / EN).",
                      candidates: ["button[aria-label=\"Men\u{00FC}\"]", // l10n:dom
                                   // Live (2026-12)
                                   "button[aria-label=\"Menu\"]",
                                   "[role=\"button\"][aria-label=\"Menu\"]"]),
        SelectorEntry(key: "menuItem",
                      purpose: "An item of the open menu; \"Log out\" is found by its text.",
                      candidates: ["[role=\"menuitem\"]"]),
        SelectorEntry(key: "dialog",
                      purpose: "Confirmation dialog after \"Log out\". Script (2026-12): both of its versions are role=dialog, titled \"Log out?\".",
                      candidates: ["[role=\"dialog\"], [data-animate-modal-popup]"]),
        SelectorEntry(key: "dialogButton",
                      purpose: "Buttons inside the confirmation dialog; the confirm button is found by its text. Script (2026-12): Log out, Cancel and sometimes Lock app.",
                      candidates: ["button, [role=\"button\"]"]),
    ]

    static func entry(_ key: String) -> SelectorEntry? {
        all.first { $0.key == key }
    }

    /// Keys are sorted so the script is identical on every build. The JSON is also a valid JavaScript expression.
    static var json: String {
        var table: [String: [String]] = [:]
        for entry in all { table[entry.key] = entry.candidates }
        guard let data = try? JSONSerialization.data(withJSONObject: table, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}
