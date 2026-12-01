import Testing
@testable import Bellcote

struct MessagePreviewTests {
    private let alex = ChatSummary(title: "Alex Morgan", avatar: "data:a", pinned: false, unread: 1, jid: "1@c.us")
    private let sam = ChatSummary(title: "Sam", avatar: "data:s", pinned: false, unread: 1, jid: "2@c.us")

    @Test func lineJoinsSenderAndText() {
        #expect(MessagePreview.line(sender: "Alex", text: "Home") == "Alex: Home")
        #expect(MessagePreview.line(sender: "Alex", text: "") == "Alex")
        #expect(MessagePreview.line(sender: "", text: "Hi") == "Hi")
    }

    @Test func lineIsOneLineAndCut() {
        #expect(MessagePreview.line(sender: "Alex", text: "a\n\nb   c") == "Alex: a b c")
        let long = MessagePreview.line(sender: "Alex", text: String(repeating: "x", count: 100))
        #expect(long == "Alex: xxxxxxx…")
        #expect(MessagePreview.line(sender: "Alex", text: "one two", maxLength: 5) == "Alex: one…")
    }

    /// The sender and the message get 8 characters each (16 in all), the ellipsis included.
    @Test func senderAndTextAreCutSeparately() {
        #expect(MessagePreview.line(sender: "Alexandra Morgan", text: "On my way home") == "Alexand…: On my w…")
        #expect(MessagePreview.line(sender: "Samantha", text: "Hi there") == "Samantha: Hi there")
        #expect(MessagePreview.line(sender: "Alexandra Morgan", text: "") == "Alexand…")
        #expect(MessagePreview.line(sender: "", text: "On my way home") == "On my w…")
        // A cut that ends on a space drops it before the ellipsis.
        #expect(MessagePreview.line(sender: "Ann", text: "Hi you there") == "Ann: Hi you…")
    }

    /// Next to a known chat's avatar the message alone shows, with 16 characters, the ellipsis included.
    @Test func avatarPreviewShowsTheMessageAlone() {
        let preview = MessagePreview(key: alex.key, sender: alex.title, text: "The meeting is at 3 PM")
        let base = MenuBarPresentation.make(mode: .avatar, unread: 1, newSenders: [alex.key], chats: [alex], labelSender: nil)
        let p = MenuBarPresentation.showing(preview, over: base, mode: .avatar, chats: [alex])
        #expect(p.title == " The meeting is…")
        let long = MessagePreview(key: alex.key, sender: alex.title, text: "Photosturnedoutnice")
        #expect(MenuBarPresentation.showing(long, over: base, mode: .avatar, chats: [alex]).title == " Photosturnedout…")
        #expect(p.avatars.map(\.avatar) == ["data:a"])
        // A photo without a caption keeps the sender's name, so the icon still says something.
        let noText = MessagePreview(key: alex.key, sender: alex.title, text: "")
        #expect(MenuBarPresentation.showing(noText, over: base, mode: .avatar, chats: [alex]).title == " Alex Mo…")
        // Without the chat there is no real avatar, so the name stays in the text.
        let unknown = MessagePreview(key: "9@c.us", sender: "New Person", text: "Hi")
        #expect(MenuBarPresentation.showing(unknown, over: base, mode: .avatar, chats: [alex]).title == " New Per…: Hi")
    }

    @Test func durationFallsBackToDefault() {
        #expect(MessagePreview.validDuration(8) == 8)
        #expect(MessagePreview.validDuration(0) == MessagePreview.defaultDuration)
        #expect(MessagePreview.validDuration(99) == MessagePreview.defaultDuration)
    }

    @Test func previewShowsInEveryMode() {
        let preview = MessagePreview(key: alex.key, sender: alex.title, text: "On my way")
        for mode in NotificationMode.allCases {
            let base = MenuBarPresentation.make(mode: mode, unread: 2, newSenders: [sam.key, alex.key],
                                                chats: [alex, sam], labelSender: "Alex")
            let p = MenuBarPresentation.showing(preview, over: base, mode: mode, chats: [alex, sam])
            #expect(p.title == (mode == .avatar ? " On my way" : " Alex Mo…: On my w…"), "mode \(mode)")
            #expect(p.accented == base.accented, "mode \(mode)")
            if mode == .avatar {
                #expect(p.avatars.map(\.avatar) == ["data:a"])
            } else {
                #expect(p.avatars.isEmpty, "mode \(mode)")
            }
        }
    }

    @Test func noPreviewLeavesModeAlone() {
        let base = MenuBarPresentation.make(mode: .fill, unread: 1, newSenders: [], chats: [], labelSender: nil)
        #expect(MenuBarPresentation.showing(nil, over: base, mode: .fill, chats: []) == base)
    }

    @Test func avatarFallsBackToInitialsForUnknownChat() {
        let preview = MessagePreview(key: "9@c.us", sender: "New Person", text: "Hi")
        let base = MenuBarPresentation.make(mode: .avatar, unread: 1, newSenders: ["9@c.us"], chats: [],
                                            labelSender: nil)
        let p = MenuBarPresentation.showing(preview, over: base, mode: .avatar, chats: [])
        #expect(p.avatars.map(\.title) == ["New Person"])
    }
}
