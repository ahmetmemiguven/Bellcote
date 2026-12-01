import Foundation
import Testing
@testable import Bellcote

@MainActor
struct MediaViewerModelTests {
    private func message(_ id: String, _ media: MessageMedia?) -> ChatMessage {
        ChatMessage(id: id, system: false, outgoing: false, text: "", media: media != nil, time: "12:00",
                    sender: "Ayşe", quote: "", status: "", attachment: media)
    }
    private func photo(_ id: String) -> ChatMessage { message(id, MessageMedia(kind: .photo, thumbKey: "t-\(id)")) }
    private func video(_ id: String) -> ChatMessage { message(id, MessageMedia(kind: .video, thumbKey: "t-\(id)")) }
    private func doc(_ id: String) -> ChatMessage { message(id, MessageMedia(kind: .document, fileName: "a.pdf")) }
    private func album(_ id: String, count: Int, thumbs: [String]) -> ChatMessage {
        message(id, MessageMedia(kind: .photo, thumbKey: thumbs.first ?? "", albumThumbs: thumbs, albumCount: count))
    }

    private var sample: [ChatMessage] {
        [photo("a"), doc("d"), album("b", count: 6, thumbs: ["t0", "t1", "t2", "t3"]), video("c")]
    }

    private func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
    }

    private static func url(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/\(name)") }

    @Test func galleryExpandsAlbumsAndSkipsOthers() {
        let items = MediaGallery.items(from: sample)
        #expect(items.map(\.id) == ["a", "b@0", "b@1", "b@2", "b@3", "b@4", "b@5", "c"])
        #expect(items.first { $0.id == "b@3" }?.thumbKey == "t3")
        #expect(items.first { $0.id == "b@4" }?.thumbKey == "")
        #expect(items.first { $0.id == "a" }?.thumbKey == "t-a")
    }

    @Test func openLandsOnClickedAlbumCell() {
        let model = MediaViewerModel(loader: { _ in nil })
        model.open(messageID: "b@2", messages: sample, chat: "Ayşe")
        #expect(model.isOpen)
        #expect(model.current?.id == "b@2")
        #expect(model.position == "3/6")
    }

    /// Albümde yalnız onun karelerinde gezilir; sohbetteki öbür fotoğraf ve videolara geçilmez.
    @Test func albumNavigationStaysInsideTheAlbum() {
        let model = MediaViewerModel(loader: { _ in nil })
        model.open(messageID: "b@0", messages: sample, chat: "Ayşe")
        model.previous()
        #expect(model.current?.id == "b@0")
        for _ in 0..<10 { model.next() }
        #expect(model.current?.id == "b@5")
        #expect(model.position == "6/6")
    }

    /// Tek fotoğraf ya da video tek başına açılır; ←/→ başka mesaja götürmez.
    @Test func singlePhotoOpensAlone() {
        let model = MediaViewerModel(loader: { _ in nil })
        model.open(messageID: "a", messages: sample, chat: "Ayşe")
        #expect(model.items.map(\.id) == ["a"])
        model.next()
        #expect(model.current?.id == "a")
        #expect(model.position == "")
    }

    @Test func albumCellIDMapsToItsMessage() {
        #expect(MediaGallery.messageID(of: "b@12") == "b")
        #expect(MediaGallery.messageID(of: "b") == "b")
        #expect(MediaGallery.messageID(of: "x@y.us") == "x@y.us")
    }

    @Test func nextAndPreviousStopAtEnds() {
        let model = MediaViewerModel(loader: { _ in nil })
        model.open(messageID: "c", messages: sample, chat: "Ayşe")
        model.next()
        #expect(model.current?.id == "c")
        model.open(messageID: "b@1", messages: sample, chat: "Ayşe")
        model.previous()
        #expect(model.current?.id == "b@0")
        model.previous()
        #expect(model.current?.id == "b@0")
    }

    @Test func singleItemHasNoPosition() {
        let model = MediaViewerModel(loader: { _ in nil })
        model.open(messageID: "a", messages: [photo("a")], chat: "Ayşe")
        #expect(model.position == "")
    }

    @Test func refreshKeepsCurrentItemWhenOlderMessagesLoad() {
        let model = MediaViewerModel(loader: { _ in nil })
        model.open(messageID: "c", messages: sample, chat: "Ayşe")
        model.refresh(messages: [photo("z")] + sample, chat: "Ayşe")
        #expect(model.current?.id == "c")
        #expect(model.items.map(\.id) == ["c"])
    }

    @Test func refreshWithAnotherChatCloses() {
        let model = MediaViewerModel(loader: { _ in nil })
        model.open(messageID: "c", messages: sample, chat: "Ayşe")
        model.refresh(messages: sample, chat: "başka")
        #expect(model.isOpen == false)
    }

    /// WhatsApp Web can drop old rows from the DOM. If the open item leaves the list in the same chat,
    /// the viewer stays open with the last known list.
    @Test func refreshKeepsCurrentItemWhenItLeavesTheList() {
        let model = MediaViewerModel(loader: { _ in nil })
        model.open(messageID: "b@4", messages: sample, chat: "Ayşe")
        model.refresh(messages: [photo("a")], chat: "Ayşe")
        #expect(model.isOpen)
        #expect(model.current?.id == "b@4")
        #expect(model.position == "5/6")
    }

    @Test func logoutClosesTheViewer() {
        let model = MediaViewerModel(loader: { _ in nil })
        model.open(messageID: "c", messages: sample, chat: "Ayşe")
        model.refresh(messages: sample, chat: "Ayşe", loggedIn: false)
        #expect(model.isOpen == false)
    }

    @Test func rapidNavigationLoadsOnlyTheSettledItem() async {
        final class Log { var ids: [String] = [] }
        let log = Log()
        let model = MediaViewerModel(settle: .milliseconds(80), loader: { item in
            log.ids.append(item.id)
            return Self.url("\(item.id).jpg")
        })
        model.open(messageID: "b@0", messages: sample, chat: "Ayşe")
        await waitUntil { model.load != .loading }
        model.next(); model.next(); model.next()
        try? await Task.sleep(for: .milliseconds(300))
        await waitUntil { model.load != .loading }
        #expect(log.ids == ["b@0", "b@3"])
        #expect(model.load == .ready(Self.url("b@3.jpg"), .image))
    }

    @Test func staleLoadDoesNotOverwriteCurrentItem() async {
        final class Gate { var pending: CheckedContinuation<URL?, Never>? }
        let gate = Gate()
        let model = MediaViewerModel(settle: .zero, loader: { item in
            if item.id == "b@0" {
                return await withCheckedContinuation { gate.pending = $0 }
            }
            return Self.url("\(item.id).jpg")
        })
        model.open(messageID: "b@0", messages: sample, chat: "Ayşe")
        await waitUntil { gate.pending != nil }
        model.next()
        await waitUntil { model.load != .loading }
        #expect(model.load == .ready(Self.url("b@1.jpg"), .image))
        gate.pending?.resume(returning: Self.url("b@0.jpg"))
        for _ in 0..<50 { await Task.yield() }
        #expect(model.current?.id == "b@1")
        #expect(model.load == .ready(Self.url("b@1.jpg"), .image))
    }

    @Test func failedLoadUsesKindText() async {
        let model = MediaViewerModel(loader: { _ in nil })
        model.open(messageID: "c", messages: sample, chat: "Ayşe")
        await waitUntil { model.load != .loading }
        #expect(model.load == .failed("This video couldn't be opened in WhatsApp"))
        #expect(MediaViewerModel.failureText(for: .photo) == "This photo couldn't be opened in WhatsApp")
    }

    @Test func closeEmptiesTheViewer() {
        let model = MediaViewerModel(loader: { _ in nil })
        model.open(messageID: "a", messages: sample, chat: "Ayşe")
        model.close()
        #expect(model.isOpen == false)
        #expect(model.current == nil)
    }

    @Test func contentKindFollowsFileType() {
        #expect(ViewerContentKind.of(Self.url("a.jpg")) == .image)
        #expect(ViewerContentKind.of(Self.url("a.heic")) == .image)
        #expect(ViewerContentKind.of(Self.url("a.mp4")) == .video)
        #expect(ViewerContentKind.of(Self.url("a.mov")) == .video)
        #expect(ViewerContentKind.of(Self.url("a.pdf")) == nil)
    }

    @Test func openLabelsFollowTheSetting() {
        #expect(MediaOpenRoute.menuTitle(kind: .video, inApp: true) == "Open")
        #expect(MediaOpenRoute.menuTitle(kind: .video, inApp: false) == "Open in QuickTime")
        #expect(MediaOpenRoute.menuTitle(kind: .document, inApp: true) == "Open")
        #expect(MediaOpenRoute.tileHelp(kind: .video, inApp: true) == "Play video")
        #expect(MediaOpenRoute.tileHelp(kind: .video, inApp: false) == "Play video in QuickTime")
        #expect(MediaOpenRoute.tileHelp(kind: .photo, inApp: false) == "Open photo")
    }

    @Test func externalOpenNeverRoutesToViewer() {
        #expect(MediaOpenRoute.toViewer(.openExternally, kind: .photo, enabled: true) == false)
        #expect(MediaOpenRoute.toViewer(.open, kind: .photo, enabled: true) == true)
        #expect(MediaOpenRoute.toViewer(.open, kind: .video, enabled: true) == true)
        #expect(MediaOpenRoute.toViewer(.open, kind: .document, enabled: true) == false)
        #expect(MediaOpenRoute.toViewer(.open, kind: .video, enabled: false) == false)
        #expect(MediaOpenRoute.toViewer(.save, kind: .photo, enabled: true) == false)
    }
}
