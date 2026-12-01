#if DEBUG
import Foundation
import Testing
@testable import Bellcote

/// Demo mode is DEBUG only. The test bundle has no Demo images, so avatars and thumbnails are empty here.
@MainActor
struct DemoModeTests {
    private func session() -> (DemoSession, AppState) {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let demo = DemoSession(state: state, media: MediaStore())
        demo.start()
        return (demo, state)
    }

    @Test func isOffWithoutTheLaunchArgument() {
        #expect(DemoMode.isOn == false)
    }

    @Test func startShowsTheShowcaseChat() throws {
        let (demo, state) = session()
        #expect(state.loggedIn)
        #expect(state.chatReady)
        #expect(state.chats.count == 7)
        #expect(state.chats.filter(\.pinned).count == 2)
        #expect(demo.unreadChats == 4)
        let current = try #require(state.chats.first { $0.key == state.currentKey })
        #expect(current.unread == 0)

        let kinds = state.messages.compactMap { $0.attachment?.kind }
        #expect(kinds == [.document, .photo, .sticker])
        let album = try #require(state.messages.first { $0.attachment?.isAlbum == true }?.attachment)
        #expect(album.albumThumbs.count == 7) // one per viewer page
        #expect(album.albumCount == 7)
        #expect(state.messages.contains { $0.outgoing && !$0.quote.isEmpty })
        #expect(state.messages.contains { !$0.outgoing && !$0.sender.isEmpty })
    }

    @Test func openingAChatReadsIt() throws {
        let (demo, state) = session()
        let emma = try #require(state.chats.first { $0.unread == 2 })
        #expect(demo.open(title: emma.title, key: emma.jid))
        #expect(state.current == emma.title)
        #expect(state.currentKey == emma.jid)
        #expect(state.chatReady)
        #expect(!state.messages.isEmpty)
        #expect(state.chats.first { $0.jid == emma.jid }?.unread == 0)
        #expect(demo.unreadChats == 3)
        #expect(!demo.open(title: "Nobody", key: ""))
    }

    @Test func searchFiltersChatsByTitle() throws {
        let (demo, state) = session()
        #expect(demo.search("").results.count == state.chats.count)
        let title = try #require(state.chats.first?.title)
        let found = demo.search(String(title.prefix(3)).uppercased())
        #expect(found.status == "ok")
        #expect(found.results.contains { $0.title == title })
        #expect(demo.search("zzzz-no-match").results.isEmpty)
    }

    @Test func sendingAddsAnOutgoingReply() throws {
        let (demo, state) = session()
        let title = try #require(state.current)
        let quoted = try #require(state.messages.first { !$0.outgoing && !$0.media })
        let before = state.messages.count
        #expect(demo.send("Hello", to: title, replyTo: quoted.id))
        #expect(state.messages.count == before + 1)
        let sent = try #require(state.messages.last)
        #expect(sent.outgoing && sent.text == "Hello")
        #expect(sent.quote == quoted.text)
        #expect(!demo.send("Hello", to: "Nobody", replyTo: nil))
    }

    @Test func droppedFilesAreAddedAsOutgoingMessages() throws {
        let (demo, state) = session()
        let title = try #require(state.current)
        let doc = FileManager.default.temporaryDirectory.appendingPathComponent("demo-\(UUID().uuidString).txt")
        try Data("hello".utf8).write(to: doc)
        defer { try? FileManager.default.removeItem(at: doc) }
        let before = state.messages.count
        demo.sendFiles(DropPlan(documents: [doc]), to: title)
        #expect(state.messages.count == before + 1)
        let sent = try #require(state.messages.last)
        #expect(sent.outgoing)
        #expect(sent.attachment?.kind == .document)
        #expect(sent.attachment?.fileName == doc.lastPathComponent)
    }

    @Test func documentsHaveNoLocalFile() {
        let (demo, _) = session()
        #expect(demo.localFile(for: MessageMedia(kind: .document, fileName: "x.pdf")) == nil)
    }
}
#endif
