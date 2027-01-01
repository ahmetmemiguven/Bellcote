import AppKit
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import Bellcote

struct MessageMediaTests {
    @Test func parsesBridgeDictionary() {
        let m = MessageMedia.parse(["mediaKind": "document", "fileName": " rapor.pdf ", "fileSize": "2,4 MB", "thumb": "t1"])
        #expect(m == MessageMedia(kind: .document, fileName: "rapor.pdf", fileSize: "2,4 MB", thumbKey: "t1"))
    }

    @Test func missingOrUnknownKindIsNil() {
        #expect(MessageMedia.parse([:]) == nil)
        #expect(MessageMedia.parse(["mediaKind": "hologram"]) == nil)
        #expect(MessageMedia.parse(["mediaKind": ""]) == nil)
    }

    @Test func typeLabelUsesShortExtension() {
        #expect(MessageMedia.typeLabel(for: "rapor.final.pdf") == "PDF")
        #expect(MessageMedia.typeLabel(for: "Sunum.KEY") == "KEY")
        #expect(MessageMedia.typeLabel(for: "README") == "")
        #expect(MessageMedia.typeLabel(for: "arsiv.uzununcauzanti") == "")
    }

    @Test func detailLineDoesNotRepeatType() {
        #expect(MessageMedia(kind: .document, fileName: "a.pdf", fileSize: "2 MB").detailLine == "2 MB · PDF")
        #expect(MessageMedia(kind: .document, fileName: "a.pdf", fileSize: "3 sayfa • PDF • 245 kB").detailLine
                == "3 sayfa • PDF • 245 kB")
        #expect(MessageMedia(kind: .document, fileName: "a.pdf").detailLine == "PDF")
        #expect(MessageMedia(kind: .document, fileName: "notlar", fileSize: "1 KB").detailLine == "1 KB")
    }

    @Test func onlyVisualKindsHaveOwnLayout() {
        #expect(MediaKind.photo.hasOwnLayout && MediaKind.video.hasOwnLayout)
        #expect(MediaKind.sticker.hasOwnLayout && MediaKind.document.hasOwnLayout)
        #expect(!MediaKind.audio.hasOwnLayout && !MediaKind.other.hasOwnLayout)
    }

    @Test func documentLabelFallsBackWhenNameMissing() {
        #expect(MessageMedia(kind: .document).label == "Document")
        #expect(MessageMedia(kind: .document, fileName: "x.zip").label == "x.zip")
    }

    @Test func plainMessageHasNoAttachmentByDefault() {
        let msg = ChatMessage(id: "1", system: false, outgoing: true, text: "selam", media: false,
                              time: "10:00", sender: "", quote: "", status: "read")
        #expect(msg.attachment == nil)
    }
}

struct DropPlanTests {
    private func url(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/wb/\(name)") }

    private func facts(_ table: [String: DropPlan.FileFacts]) -> (URL) -> DropPlan.FileFacts {
        { u in
            table[u.lastPathComponent] ?? DropPlan.FileFacts(isDirectory: false, size: 10,
                                                              type: UTType(filenameExtension: u.pathExtension))
        }
    }

    @Test func documentModeSendsPhotosAsOriginalDocuments() {
        let plan = DropPlan.make([url("a.jpg"), url("b.mov"), url("c.pdf")], asDocuments: true, facts: facts([:]))
        #expect(plan.media.isEmpty)
        #expect(plan.documents.map(\.lastPathComponent) == ["a.jpg", "b.mov", "c.pdf"])
        #expect(plan.asDocuments)
        #expect(SendConfirmCard.summary(for: plan, size: { _ in nil }) == "3 files · sent as documents (original quality)")
    }

    @Test func splitsMediaFromDocuments() {
        let plan = DropPlan.make([url("a.jpg"), url("b.mov"), url("c.pdf"), url("d.heic"), url("e.zip")],
                                 facts: facts([:]))
        #expect(plan.media.map(\.lastPathComponent) == ["a.jpg", "b.mov", "d.heic"])
        #expect(plan.documents.map(\.lastPathComponent) == ["c.pdf", "e.zip"])
        #expect(plan.rejected.isEmpty)
        #expect(plan.rejectionSummary == nil)
    }

    @Test func rejectsDirectoriesUnreadableAndHugeFiles() {
        let plan = DropPlan.make([url("klasor"), url("gizli.txt"), url("dev.mp4"), url("ok.txt")], facts: facts([
            "klasor": .init(isDirectory: true, size: 0, type: .folder),
            "gizli.txt": .init(isDirectory: false, size: nil, type: .plainText),
            "dev.mp4": .init(isDirectory: false, size: DropPlan.maxFileBytes + 1, type: .mpeg4Movie)
        ]))
        #expect(plan.files.map(\.lastPathComponent) == ["ok.txt"])
        #expect(plan.rejected.map(\.reason) == [.directory, .unreadable, .tooLarge])
        #expect(plan.rejectionSummary?.hasPrefix("3 files weren't sent") == true)
    }

    @Test func singleRejectionNamesTheFile() {
        let plan = DropPlan.make([url("klasor")], facts: facts([
            "klasor": .init(isDirectory: true, size: 0, type: .folder)
        ]))
        #expect(plan.isEmpty)
        #expect(plan.rejectionSummary == "klasor wasn't sent: folders can't be sent")
    }

    @Test func enforcesCountAndTotalLimits() {
        let many = (0..<(DropPlan.maxFiles + 2)).map { url("f\($0).txt") }
        let counted = DropPlan.make(many, facts: facts([:]))
        #expect(counted.files.count == DropPlan.maxFiles)
        #expect(counted.rejected.map(\.reason) == [.tooMany, .tooMany])

        let big = DropPlan.FileFacts(isDirectory: false, size: DropPlan.maxFileBytes, type: .data)
        let total = DropPlan.make([url("1.bin"), url("2.bin"), url("3.bin")],
                                  facts: facts(["1.bin": big, "2.bin": big, "3.bin": big]))
        #expect(total.files.count == 2)
        #expect(total.rejected.map(\.reason) == [.totalTooLarge])
    }

    @Test func ignoresDuplicatesAndWebURLs() {
        let plan = DropPlan.make([url("a.png"), url("a.png"), URL(string: "https://example.com/x.png")!],
                                 facts: facts([:]))
        #expect(plan.media.count == 1)
        #expect(plan.rejected.isEmpty)
    }

    @Test func realFileFactsReadTheDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("not.txt")
        try Data("merhaba".utf8).write(to: file)

        let f = DropPlan.facts(for: file)
        #expect(!f.isDirectory)
        #expect(f.size == 7)
        #expect(DropPlan.facts(for: dir).isDirectory)
        #expect(DropPlan.make([file, dir]).documents == [file])
    }
}

struct UploadChunksTests {
    @Test func coversTheWholeFileWithoutOverlap() {
        #expect(UploadChunks.ranges(total: 10, chunk: 4) == [0..<4, 4..<8, 8..<10])
        #expect(UploadChunks.ranges(total: 8, chunk: 4) == [0..<4, 4..<8])
        #expect(UploadChunks.ranges(total: 3, chunk: 4) == [0..<3])
    }

    @Test func emptyFileStillGetsOneChunk() {
        #expect(UploadChunks.ranges(total: 0) == [0..<0])
    }
}

@MainActor struct MediaStoreTests {
    static let png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII="

    @Test func decodesOnlyBase64ImageDataURLs() {
        #expect(MediaStore.image(fromDataURL: Self.png) != nil)
        #expect(MediaStore.image(fromDataURL: "https://example.com/a.png") == nil)
        #expect(MediaStore.image(fromDataURL: "data:image/png,notbase64") == nil)
        #expect(MediaStore.image(fromDataURL: "data:text/plain;base64,aGk=") == nil)
    }

    @Test func decodesOffMainIntoBitmapWithPixelSize() throws {
        let decoded = try #require(MediaStore.decodedImage(fromDataURL: Self.png))
        #expect(decoded.size == NSSize(width: 1, height: 1))
        #expect(MediaStore.decodedImage(fromDataURL: "data:image/png,notbase64") == nil)
    }

    @Test func enqueuedThumbnailArrivesAsynchronously() async throws {
        let store = MediaStore()
        store.enqueueThumbnail(key: "k", dataURL: Self.png)
        for _ in 0..<200 where store.thumbnail("k") == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.thumbnail("k") != nil)
    }

    @Test func resetDropsThumbnailsStillDecoding() async throws {
        let store = MediaStore()
        store.enqueueThumbnail(key: "k", dataURL: Self.png)
        store.reset()
        try await Task.sleep(for: .milliseconds(200))
        #expect(store.thumbnail("k") == nil)
    }

    @Test func thumbnailsAreBoundedOldestFirst() {
        let store = MediaStore()
        for i in 0..<(MediaStore.maxThumbnails + 3) {
            store.addThumbnail(key: "k\(i)", dataURL: Self.png)
        }
        #expect(store.thumbnails.count == MediaStore.maxThumbnails)
        #expect(store.thumbnail("k0") == nil)
        #expect(store.thumbnail("k\(MediaStore.maxThumbnails + 2)") != nil)
        #expect(store.thumbnail("") == nil)
    }

    @Test func localFilesMustStillExist() async throws {
        let store = MediaStore()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("wb-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: file)
        store.register(file)
        #expect(await store.localFile(named: file.lastPathComponent) == file)
        try FileManager.default.removeItem(at: file)
        #expect(await store.localFile(named: file.lastPathComponent) == nil)
        #expect(await store.localFile(named: "") == nil)
    }

    /// A document saved on a network volume that went away must not freeze the app, or make every click wait.
    @Test func aFileOnASilentVolumeIsForgotten() async {
        let store = MediaStore(), gate = DispatchSemaphore(value: 0)
        defer { gate.signal() }
        store.register(URL(fileURLWithPath: "/Volumes/gone/a.pdf"))
        store.register(URL(fileURLWithPath: "/Volumes/gone/a.pdf"), as: "card.pdf")
        #expect(await store.localFile(named: "a.pdf", within: .milliseconds(20), exists: { _ in gate.wait(); return true }) == nil)
        #expect(store.localFiles.isEmpty)
    }

    @Test func resetForgetsEverything() {
        let store = MediaStore()
        store.addThumbnail(key: "k", dataURL: Self.png)
        store.register(URL(fileURLWithPath: "/tmp/a.txt"))
        store.setDownloading("a.txt", true)
        store.upload = .sending(count: 1)
        store.reset()
        #expect(store.thumbnails.isEmpty && store.localFiles.isEmpty && store.downloading.isEmpty)
        #expect(store.upload == .idle)
    }
}

@MainActor struct MediaLayoutTests {
    @Test func photoSizeKeepsAspectWithinBounds() {
        let wide = NSImage(size: NSSize(width: 1000, height: 100))
        let tall = NSImage(size: NSSize(width: 100, height: 1000))
        let square = NSImage(size: NSSize(width: 500, height: 500))
        #expect(PhotoTile.size(for: wide).height == PhotoTile.heightRange.lowerBound)
        #expect(PhotoTile.size(for: tall).height == PhotoTile.heightRange.upperBound)
        #expect(PhotoTile.size(for: square) == CGSize(width: PhotoTile.maxWidth, height: PhotoTile.maxWidth))
        #expect(PhotoTile.size(for: nil).width == PhotoTile.maxWidth)
    }

    @Test func uploadFailuresHaveReadableMessages() {
        #expect(WebController.uploadMessage(for: "wrong-chat") == "The chat changed, so the files weren't sent")
        #expect(WebController.uploadMessage(for: "anything") == "Couldn't send the files")
    }
}

struct AlbumTests {
    @Test func parsesAlbumAndBuildsCellMessages() {
        let m = MessageMedia.parse(["mediaKind": "photo", "thumb": "a", "albumThumbs": ["a", "b", "c", "d"],
                                    "albumCount": NSNumber(value: 6)])
        #expect(m?.isAlbum == true)
        #expect(m?.label == "6 photos")
        let msg = ChatMessage(id: "album-x", system: false, outgoing: true, text: "", media: true, time: "00:46",
                              sender: "", quote: "", status: "read", attachment: m)
        let cell = msg.albumCell(2)
        #expect(cell.id == "album-x@2")
        #expect(cell.attachment == MessageMedia(kind: .photo, thumbKey: "c"))
        #expect(MediaCache.folderName(for: cell.id) != MediaCache.folderName(for: msg.albumCell(1).id))
    }

    @Test func onlyTheOlderAlbumShapeHasNoReply() {
        let media = MessageMedia(kind: .photo, thumbKey: "a", albumThumbs: ["a", "b", "c"], albumCount: 3)
        func msg(_ id: String) -> ChatMessage {
            ChatMessage(id: id, system: false, outgoing: false, text: "", media: true, time: "12:25",
                        sender: "", quote: "", status: "", attachment: media, day: "")
        }
        #expect(msg("album-x-y-3").canReply == false)
        #expect(msg("3AEE98B41A8A0AB330C4").canReply == true)
    }

    @Test func singlePhotoIsNotAnAlbum() {
        #expect(MessageMedia.parse(["mediaKind": "photo", "thumb": "a"])?.isAlbum == false)
    }
}
