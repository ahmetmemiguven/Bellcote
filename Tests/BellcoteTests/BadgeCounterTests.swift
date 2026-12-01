import Foundation
import Testing
@testable import Bellcote

struct BadgeCounterTests {
    @Test func resetsOnAcknowledgeAndCountsNewOnly() {
        var b = BadgeCounter()
        b.update(total: 5, popoverOpen: false)
        #expect(b.displayed == 5)
        b.acknowledge()
        #expect(b.displayed == 0)
        b.update(total: 7, popoverOpen: false)
        #expect(b.displayed == 2)
    }

    @Test func messagesArrivingWhileOpenAreSeen() {
        var b = BadgeCounter()
        b.acknowledge()
        b.update(total: 3, popoverOpen: true)
        #expect(b.displayed == 0)
        b.update(total: 4, popoverOpen: false)
        #expect(b.displayed == 1) // baseline rose to 3 while open; only the 4th, after closing, counts
    }

    @Test func readingLowersThresholdSoLaterMessagesCount() {
        var b = BadgeCounter()
        b.update(total: 6, popoverOpen: false)
        b.acknowledge()
        b.update(total: 2, popoverOpen: false) // read on another device
        #expect(b.displayed == 0)
        b.update(total: 3, popoverOpen: false)
        #expect(b.displayed == 1)
    }

    @Test func severalMessagesFromSameChatAreEachCounted() {
        var b = BadgeCounter()
        b.update(total: 2, popoverOpen: false)
        b.acknowledge()
        // 3 messages from one chat: the title goes 2 → 3, but 3 notifications arrive.
        for _ in 0..<3 { b.noteIncoming(popoverOpen: false) }
        b.update(total: 3, popoverOpen: false)
        #expect(b.displayed == 3)
        b.acknowledge()
        #expect(b.displayed == 0)
    }

    @Test func notificationsWhileOpenAreNotCountedAndReadingElsewhereResets() {
        var b = BadgeCounter()
        b.noteIncoming(popoverOpen: true)
        #expect(b.displayed == 0)
        b.update(total: 4, popoverOpen: false)
        b.acknowledge()
        b.noteIncoming(popoverOpen: false)
        b.noteIncoming(popoverOpen: false)
        b.update(total: 5, popoverOpen: false)
        #expect(b.displayed == 2)
        b.update(total: 4, popoverOpen: false) // read on the phone
        #expect(b.displayed == 0)
    }

    @Test func startsAtZero() {
        #expect(BadgeCounter().displayed == 0)
    }

    @Test func titleDifferenceWinsWhenLargerThanNotificationCount() {
        // If the title rises without a notification (e.g. a muted chat), the difference still shows.
        var b = BadgeCounter()
        b.update(total: 1, popoverOpen: false)
        b.acknowledge()
        b.noteIncoming(popoverOpen: false)
        b.update(total: 4, popoverOpen: false)
        #expect(b.displayed == 3)
    }

    @Test func updateWhileOpenClearsPendingNotifications() {
        var b = BadgeCounter()
        b.noteIncoming(popoverOpen: false)
        b.noteIncoming(popoverOpen: false)
        #expect(b.displayed == 2)
        b.update(total: 0, popoverOpen: true)
        #expect(b.displayed == 0)
    }

    @Test func chatUnreadIncreasesCountEachMessage() {
        var b = BadgeCounter()
        b.update(chatUnread: ["A": 0, "B": 2], popoverOpen: false)
        b.update(total: 1, popoverOpen: false)
        b.acknowledge()
        // 3 messages from A (one notification), title 1 → 2
        b.noteIncoming(popoverOpen: false)
        b.update(total: 2, popoverOpen: false)
        b.update(chatUnread: ["A": 1, "B": 2], popoverOpen: false)
        b.update(chatUnread: ["A": 3, "B": 2], popoverOpen: false)
        #expect(b.displayed == 3)
        // 2 messages from B, though the list no longer shows A
        b.update(chatUnread: ["B": 4], popoverOpen: false)
        #expect(b.displayed == 5)
        b.update(chatUnread: ["A": 4, "B": 4], popoverOpen: false)
        #expect(b.displayed == 6)
        b.acknowledge()
        #expect(b.displayed == 0)
        b.update(chatUnread: ["A": 5], popoverOpen: true, openChat: "A")
        #expect(b.displayed == 0)
    }

    @Test func otherChatsStillCountWhileThePopoverIsOpen() {
        var b = BadgeCounter()
        b.update(chatUnread: ["A": 0, "B": 0], popoverOpen: false)
        b.acknowledge()
        #expect(b.update(chatUnread: ["A": 1, "B": 2], popoverOpen: true, openChat: "A") == ["B"])
        b.update(total: 1, popoverOpen: true)
        #expect(b.displayed == 2)
        // Reading B in the popover clears it again.
        b.update(chatUnread: ["A": 0, "B": 0], popoverOpen: true, openChat: "B")
        #expect(b.displayed == 0)
    }

    @Test func readingAnOldChatElsewhereKeepsNewMessages() {
        var b = BadgeCounter()
        b.update(chatUnread: ["A": 0, "B": 1, "C": 1], popoverOpen: false)
        b.update(total: 2, popoverOpen: false)
        b.acknowledge()
        b.update(chatUnread: ["A": 3, "B": 1, "C": 1], popoverOpen: false)
        b.update(total: 3, popoverOpen: false)
        #expect(b.displayed == 3)
        b.update(chatUnread: ["A": 3, "B": 0, "C": 1], popoverOpen: false) // B read on the phone
        b.update(total: 2, popoverOpen: false)
        #expect(b.displayed == 3)
        b.update(chatUnread: ["A": 0, "B": 0, "C": 1], popoverOpen: false)
        b.update(total: 1, popoverOpen: false)
        #expect(b.displayed == 0)
    }

    @Test func listFrozenWhileOpenIsNotCountedAfterClose() {
        var b = BadgeCounter()
        b.update(chatUnread: ["C": 0], popoverOpen: false)
        b.acknowledge()
        // while open (search) the list is frozen and C gets 2 messages; on close the first list arrives
        let t0 = Date()
        b.popoverClosedDuringSearch(now: t0)
        b.update(chatUnread: ["C": 2], popoverOpen: false, now: t0.addingTimeInterval(1))
        #expect(b.displayed == 0)
        b.update(chatUnread: ["C": 3], popoverOpen: false, now: t0.addingTimeInterval(5))
        #expect(b.displayed == 1)
    }

    @Test func normalCloseCountsFirstMessage() {
        var b = BadgeCounter()
        b.update(chatUnread: ["A": 0], popoverOpen: false)
        b.update(total: 0, popoverOpen: false)
        b.acknowledge()
        b.update(chatUnread: ["A": 1], popoverOpen: false)
        b.noteIncoming(popoverOpen: false)
        b.update(total: 1, popoverOpen: false)
        b.update(chatUnread: ["A": 3], popoverOpen: false)
        #expect(b.displayed == 3)
    }

    @Test func searchCloseFlagExpires() {
        var b = BadgeCounter()
        b.update(chatUnread: ["A": 0], popoverOpen: false)
        let t0 = Date()
        b.popoverClosedDuringSearch(now: t0)
        b.update(chatUnread: ["A": 2], popoverOpen: false, now: t0.addingTimeInterval(10))
        #expect(b.displayed == 2)
    }

    @Test func everythingReadClearsEvenIfChatLeftList() {
        var b = BadgeCounter()
        b.update(chatUnread: ["A": 0, "B": 0], popoverOpen: false)
        b.update(total: 0, popoverOpen: false)
        b.acknowledge()
        b.update(chatUnread: ["A": 2, "B": 0], popoverOpen: false)
        b.update(total: 1, popoverOpen: false)
        #expect(b.displayed == 2)
        b.update(chatUnread: ["B": 0], popoverOpen: false)
        b.update(total: 0, popoverOpen: false)
        #expect(b.displayed == 0)
    }

    @Test func staleListsDuringSearchWindowAreAllRecordOnly() {
        var b = BadgeCounter()
        b.update(chatUnread: ["C": 0], popoverOpen: false)
        let t0 = Date()
        b.popoverClosedDuringSearch(now: t0)
        b.update(chatUnread: ["C": 0, "D": 1], popoverOpen: false, now: t0.addingTimeInterval(0.1))
        b.update(chatUnread: ["C": 2, "D": 1], popoverOpen: false, now: t0.addingTimeInterval(0.5))
        #expect(b.displayed == 0)
    }

    /// While locked nothing is shown, whichever way the count rose, and the real count returns on unlock.
    @Test func lockedShowsNothingAndUnlockRestores() {
        var b = BadgeCounter()
        b.update(chatUnread: ["a": 0], popoverOpen: false)
        b.update(total: 0, popoverOpen: false)
        b.update(chatUnread: ["a": 2], popoverOpen: false)
        #expect(b.displayed(deliversAlerts: false) == 0)
        #expect(b.displayed(deliversAlerts: true) == b.displayed)
        #expect(b.displayed > 0)
    }
}
