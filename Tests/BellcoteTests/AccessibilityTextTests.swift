import Testing
@testable import Bellcote

struct AccessibilityTextTests {
    private func msg(outgoing: Bool, text: String = "Merhaba", sender: String = "",
                     quote: String = "", status: String = "read", time: String = "14:32") -> ChatMessage {
        ChatMessage(id: "1", system: false, outgoing: outgoing, text: text, media: false,
                    time: time, sender: sender, quote: quote, status: status)
    }

    @Test func menuBarReadsUnreadAndLatestSender() {
        #expect(AccessibilityText.menuBar(unread: 3, latestSender: "Mervan", loggedIn: true)
                == "Bellcote, 3 unread messages, latest from Mervan")
        #expect(AccessibilityText.menuBar(unread: 2, latestSender: nil, loggedIn: true)
                == "Bellcote, 2 unread messages")
        #expect(AccessibilityText.menuBar(unread: 0, latestSender: "Mervan", loggedIn: true)
                == "Bellcote, no unread messages")
        #expect(AccessibilityText.menuBar(unread: 5, latestSender: "Mervan", loggedIn: false)
                == "Bellcote, WhatsApp not connected")
    }

    @Test func unreadMatchesBadgeCap() {
        #expect(AccessibilityText.unread(99) == "99 unread messages")
        #expect(AccessibilityText.unread(120) == "More than 99 unread messages")
    }

    @Test func bubbleValueListsUnreadPinAndShortcut() {
        let chat = ChatSummary(title: "Mervan", avatar: "", pinned: true, unread: 3)
        #expect(AccessibilityText.bubbleValue(chat, shortcut: "⌘2")
                == "3 unread messages, pinned, shortcut ⌘2")
        let quiet = ChatSummary(title: "Ayşe", avatar: "", pinned: false, unread: 0)
        #expect(AccessibilityText.bubbleValue(quiet, shortcut: nil) == "")
    }

    @Test func outgoingMessageReadsYouTimeAndStatus() {
        #expect(AccessibilityText.message(msg(outgoing: true)) == "You: Merhaba. 14:32, read")
        #expect(AccessibilityText.message(msg(outgoing: true, status: "pending"))
                == "You: Merhaba. 14:32, sending")
    }

    @Test func incomingMessageReadsSenderAndQuote() {
        #expect(AccessibilityText.message(msg(outgoing: false, sender: "Mervan", quote: "Nasılsın?"))
                == "Mervan: Merhaba. Reply to: Nasılsın?. 14:32")
        // One-to-one chats have no sender: text and time only.
        #expect(AccessibilityText.message(msg(outgoing: false)) == "Merhaba. 14:32")
    }

    @Test func searchTexts() {
        #expect(AccessibilityText.searchRow(title: "Ayşe", subtitle: "Kişi") == "Ayşe, Kişi")
        #expect(AccessibilityText.searchRow(title: "Ayşe", subtitle: "") == "Ayşe")
        #expect(AccessibilityText.searchSelection(title: "Ayşe", index: 1, count: 7) == "Ayşe, 2 / 7")
        #expect(AccessibilityText.searchResults(count: 0) == "No results")
        #expect(AccessibilityText.searchResults(count: 7) == "7 results")
    }
}
