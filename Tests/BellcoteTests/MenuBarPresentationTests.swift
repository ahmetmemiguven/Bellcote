import AppKit
import Testing
@testable import Bellcote

struct MenuBarPresentationTests {
    private func chat(_ t: String, unread: Int = 1) -> ChatSummary {
        ChatSummary(title: t, avatar: "data:x", pinned: false, unread: unread)
    }

    @Test func repeatSenderMovesToNewestAndReentersStack() {
        var senders: [String] = []
        for n in ["A", "B", "C", "D", "E", "F"] { senders = MenuBarPresentation.recording(sender: n, in: senders) }
        let chats = ["A", "B", "C", "D", "E", "F"].map { chat($0) }
        func stack() -> [String] {
            MenuBarPresentation.make(mode: .avatar, unread: 6, newSenders: senders, chats: chats, labelSender: nil)
                .avatars.map(\.title)
        }
        #expect(stack() == ["B", "C", "D", "E", "F"])
        senders = MenuBarPresentation.recording(sender: "A", in: senders)
        #expect(stack() == ["C", "D", "E", "F", "A"])
        #expect(senders.filter { $0 == "A" }.count == 1)
    }

    @Test func sameTitleDifferentChatsGetSeparateStackSlots() {
        let a1 = ChatSummary(title: "Ali", avatar: "data:1", pinned: false, unread: 1, jid: "1@c.us")
        let a2 = ChatSummary(title: "Ali", avatar: "data:2", pinned: false, unread: 1, jid: "2@c.us")
        var senders: [String] = []
        for tag in ["1@c.us", "2@c.us"] {
            senders = MenuBarPresentation.recording(
                sender: MenuBarPresentation.senderKey(tag: tag, title: "Ali", chats: [a1, a2]), in: senders)
        }
        let p = MenuBarPresentation.make(mode: .avatar, unread: 2, newSenders: senders, chats: [a1, a2], labelSender: nil)
        #expect(p.avatars.map(\.avatar) == ["data:1", "data:2"])
    }

    @Test func tagIgnoredWhenPageHasNoIDs() {
        let c = ChatSummary(title: "Ali", avatar: "data:1", pinned: false, unread: 1)
        let key = MenuBarPresentation.senderKey(tag: "1@c.us", title: "Ali", chats: [c])
        #expect(key == "Ali")
        let p = MenuBarPresentation.make(mode: .avatar, unread: 1, newSenders: [key], chats: [c], labelSender: nil)
        #expect(p.avatars.first?.avatar == "data:1")
    }

    @Test func senderKeyFallsBackToChatThenTitle() {
        let c = ChatSummary(title: "Ali", avatar: "", pinned: false, unread: 1, jid: "1@c.us")
        #expect(MenuBarPresentation.senderKey(tag: "", title: "Ali", chats: [c]) == "1@c.us")
        #expect(MenuBarPresentation.senderKey(tag: "", title: "Veli", chats: [c]) == "Veli")
        let noID = ChatSummary(title: "Veli", avatar: "", pinned: false, unread: 1)
        #expect(noID.key == "Veli")
        let p = MenuBarPresentation.make(mode: .avatar, unread: 1, newSenders: ["9@c.us"],
                                         senderTitles: ["9@c.us": "Yeni Kişi"], chats: [], labelSender: nil)
        #expect(p.avatars.first?.title == "Yeni Kişi")
    }

    @Test func badgeShowsCountOnly() {
        let p = MenuBarPresentation.make(mode: .badge, unread: 3, newSenders: ["A"], chats: [chat("A")], labelSender: "A")
        #expect(p.title == " 3" && !p.accented && p.avatars.isEmpty)
        #expect(MenuBarPresentation.make(mode: .badge, unread: 0, newSenders: [], chats: [], labelSender: nil).title == "")
    }

    @Test func labelShowsSenderThenCount() {
        #expect(MenuBarPresentation.make(mode: .label, unread: 2, newSenders: [], chats: [], labelSender: "Mervan").title == " Mervan")
        #expect(MenuBarPresentation.make(mode: .label, unread: 2, newSenders: [], chats: [], labelSender: nil).title == " 2")
    }

    @Test func fillAccentsWhileUnread() {
        #expect(MenuBarPresentation.make(mode: .fill, unread: 1, newSenders: [], chats: [], labelSender: nil).accented)
        #expect(!MenuBarPresentation.make(mode: .fill, unread: 0, newSenders: [], chats: [], labelSender: nil).accented)
    }

    @Test func oldUnreadChatsDoNotBlockAvatar() {
        // B was already unread (seen); only A sent a new message
        let p = MenuBarPresentation.make(mode: .avatar, unread: 1, newSenders: ["A"],
                                         chats: [chat("A"), chat("B")], labelSender: nil)
        #expect(p.avatars.map(\.title) == ["A"] && p.title == "")
    }

    @Test func stacksLatestFiveSendersOldestFirst() {
        let names = ["A", "B", "C", "D", "E", "F", "G"]
        let p = MenuBarPresentation.make(mode: .avatar, unread: 7, newSenders: names,
                                         chats: names.map { chat($0) }, labelSender: nil)
        #expect(p.avatars.map(\.title) == ["C", "D", "E", "F", "G"])
    }

    @Test func senderWithoutKnownChatFallsBackToInitials() {
        let p = MenuBarPresentation.make(mode: .avatar, unread: 1, newSenders: ["Ali Veli"],
                                         chats: [], labelSender: nil)
        #expect(p.avatars.count == 1 && p.avatars[0].avatar.isEmpty && p.avatars[0].initials == "AV")
    }

    @Test func noNewSendersFallsBackToCount() {
        let p = MenuBarPresentation.make(mode: .avatar, unread: 3, newSenders: [],
                                         chats: [chat("A")], labelSender: nil)
        #expect(p.avatars.isEmpty && p.title == " 3")
    }

    @Test func countIsCappedAt99Plus() {
        #expect(MenuBarPresentation.make(mode: .badge, unread: 99, newSenders: [], chats: [], labelSender: nil).title == " 99")
        #expect(MenuBarPresentation.make(mode: .badge, unread: 100, newSenders: [], chats: [], labelSender: nil).title == " 99+")
    }

    @Test func labelIgnoresEmptySenderAndClearsWithoutUnread() {
        #expect(MenuBarPresentation.make(mode: .label, unread: 2, newSenders: [], chats: [], labelSender: "").title == " 2")
        #expect(MenuBarPresentation.make(mode: .label, unread: 0, newSenders: [], chats: [], labelSender: "Mervan").title == "")
    }

    @Test func avatarStackClearsWhenBadgeResets() {
        let p = MenuBarPresentation.make(mode: .avatar, unread: 0, newSenders: ["A"],
                                         chats: [chat("A")], labelSender: nil)
        #expect(p.avatars.isEmpty && p.title == "")
    }

    @Test func avatarStackUsesKnownChatPhoto() {
        let known = ChatSummary(title: "A", avatar: "data:image/png;base64,xyz", pinned: true, unread: 2)
        let p = MenuBarPresentation.make(mode: .avatar, unread: 1, newSenders: ["A"],
                                         chats: [known], labelSender: nil)
        #expect(p.avatars == [known])
    }

    @Test func recordingAppendsNewSenderAndKeepsOrder() {
        #expect(MenuBarPresentation.recording(sender: "A", in: []) == ["A"])
        #expect(MenuBarPresentation.recording(sender: "C", in: ["A", "B"]) == ["A", "B", "C"])
        #expect(MenuBarPresentation.recording(sender: "B", in: ["A", "B"]) == ["A", "B"])
    }
}

/// The icon fill mode: macOS doesn't tint status item images, so the color must be in the image itself.
@MainActor struct TintedStatusIconTests {
    @Test func colorFillsOnlyTheIconsShape() throws {
        let size = NSSize(width: 18, height: 18)
        let mask = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            NSRect(x: 0, y: 0, width: 9, height: 18).fill()
            return true
        }
        mask.isTemplate = true
        let icon = AppDelegate.tinted(mask, with: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        #expect(!icon.isTemplate)
        #expect(icon.size == size)

        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 18, pixelsHigh: 18, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let inside = try #require(bitmap.colorAt(x: 4, y: 9)), outside = try #require(bitmap.colorAt(x: 14, y: 9))
        #expect(inside.alphaComponent > 0.99 && inside.redComponent > 0.9)
        #expect(inside.greenComponent < 0.2 && inside.blueComponent < 0.2)
        #expect(outside.alphaComponent < 0.01)
    }
}
