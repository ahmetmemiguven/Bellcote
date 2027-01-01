import Foundation
import Testing
@testable import Bellcote

struct MediaCacheTests {
    @Test func folderNameIsSafeAndDropsSequenceSuffix() {
        #expect(MediaCache.folderName(for: "true_905551112233@c.us_3EB0ABC#2") == "true_905551112233_c_us_3EB0ABC")
        #expect(MediaCache.folderName(for: "a/../b") == "a____b")
        #expect(MediaCache.folderName(for: "id#x") == "id_x")
        #expect(MediaCache.folderName(for: String(repeating: "a", count: 500)).count == 160)
    }

    @Test func safeFileNameStripsSeparatorsAndHiddenPrefix() {
        #expect(MediaCache.safeFileName("WhatsApp Video 2026-11-27 at 14.03.12.mp4", fallback: "x")
                == "WhatsApp Video 2026-11-27 at 14.03.12.mp4")
        #expect(MediaCache.safeFileName("../../etc/passwd", fallback: "x") == "-..-etc-passwd")
        #expect(MediaCache.safeFileName("  ", fallback: "medya") == "medya")
        #expect(MediaCache.safeFileName("..", fallback: "medya") == "medya")
    }

    private func entry(_ name: String, mb: Int64, daysAgo: Double, now: Date) -> MediaCache.Entry {
        MediaCache.Entry(url: URL(fileURLWithPath: "/c/\(name)"), bytes: mb << 20,
                         used: now.addingTimeInterval(-daysAgo * 86_400))
    }

    @Test func pruneRemovesOldThenOldestOverLimit() {
        let now = Date()
        let entries = [
            entry("old", mb: 10, daysAgo: 8, now: now),
            entry("a", mb: 400, daysAgo: 3, now: now),
            entry("b", mb: 400, daysAgo: 2, now: now),
            entry("c", mb: 400, daysAgo: 1, now: now),
        ]
        let removed = MediaCache.pruneList(entries, now: now).map(\.lastPathComponent)
        #expect(removed == ["old", "a"])
    }

    @Test func pruneKeepsJustDownloadedEvenIfHuge() {
        let now = Date()
        let big = entry("big", mb: 2048, daysAgo: 0, now: now)
        let other = entry("other", mb: 10, daysAgo: 0.5, now: now)
        let removed = MediaCache.pruneList([big, other], now: now, keep: big.url)
        #expect(removed == [other.url])
    }

    @Test func pruneLeavesSmallFreshCacheAlone() {
        let now = Date()
        #expect(MediaCache.pruneList([entry("a", mb: 5, daysAgo: 1, now: now)], now: now).isEmpty)
    }

    @Test func targetAndLookupRoundTrip() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("wb-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = MediaCache(root: root)
        #expect(cache.existing(for: "m1") == nil)
        let target = try #require(cache.prepareTarget(for: "m1#1", suggestedName: "video.mp4"))
        #expect(target.lastPathComponent == "video.mp4")
        FileManager.default.createFile(atPath: target.path, contents: Data())
        #expect(cache.existing(for: "m1") == nil)
        try Data([1, 2, 3]).write(to: target)
        // Data written but the download didn't finish (no marker): a partial file isn't found either.
        #expect(cache.existing(for: "m1") == nil)
        #expect(cache.markComplete(target))
        #expect(cache.existing(for: "m1") == target)
        cache.clear()
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }

    /// The app quit mid-download and left a partial file on disk. On the next launch it must not count
    /// as found; downloading again resets the folder and removes the marker.
    @Test func interruptedDownloadIsNotACacheHit() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("wb-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = MediaCache(root: root)

        let partial = try #require(cache.prepareTarget(for: "m2", suggestedName: "video.mp4"))
        try Data(repeating: 7, count: 4096).write(to: partial)
        #expect(cache.existing(for: "m2") == nil)

        #expect(cache.markComplete(partial))
        #expect(cache.existing(for: "m2") == partial)

        let again = try #require(cache.prepareTarget(for: "m2", suggestedName: "video.mp4"))
        try Data([1]).write(to: again)
        #expect(cache.existing(for: "m2") == nil)
    }

    @Test func fetchFailureMessagesNameTheKind() {
        #expect(WebController.fetchFailureMessage(for: .video) == "Couldn't download the video")
        #expect(WebController.fetchFailureMessage(for: .photo) == "Couldn't download the photo")
        #expect(WebController.fetchFailureMessage(for: .document) == "Couldn't download the file")
    }
}

struct CacheFileNameTests {
    @Test func namesFollowWhatsAppStyleWithMimeExtension() {
        var c = DateComponents()
        c.year = 2026; c.month = 11; c.day = 27; c.hour = 17; c.minute = 44; c.second = 23
        let date = Calendar.current.date(from: c)!
        #expect(WebController.cacheFileName(kind: .video, mime: "video/mp4", date: date)
                == "WhatsApp Video 2026-11-27 at 17.44.23.mp4")
        #expect(WebController.cacheFileName(kind: .photo, mime: "", date: date)
                == "WhatsApp Image 2026-11-27 at 17.44.23.jpeg")
    }
}

extension CacheFileNameTests {
    @Test func extensionFollowsTheMimeTypeOrTheKind() {
        let date = Date(timeIntervalSinceReferenceDate: 0)
        #expect(WebController.cacheFileName(kind: .video, mime: "video/quicktime", date: date).hasSuffix(".mov"))
        #expect(WebController.cacheFileName(kind: .video, mime: "", date: date).hasSuffix(".mp4"))
        #expect(WebController.cacheFileName(kind: .photo, mime: "image/png", date: date).hasSuffix(".png"))
        #expect(WebController.cacheFileName(kind: .photo, mime: "image/jpeg", date: date).hasSuffix(".jpeg"))
        #expect(WebController.cacheFileName(kind: .photo, mime: "", date: date).hasPrefix("WhatsApp Image "))
    }
}

struct UniqueURLTests {
    @Test func numbersCollidingNames() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wb-unique-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let first = WebController.uniqueURL(in: dir, name: "video.mp4")
        #expect(first.lastPathComponent == "video.mp4")
        FileManager.default.createFile(atPath: first.path, contents: Data([1]))

        let second = WebController.uniqueURL(in: dir, name: "video.mp4")
        #expect(second.lastPathComponent == "video (1).mp4")
        FileManager.default.createFile(atPath: second.path, contents: Data([1]))
        #expect(WebController.uniqueURL(in: dir, name: "video.mp4").lastPathComponent == "video (2).mp4")

        FileManager.default.createFile(atPath: dir.appendingPathComponent("notlar").path, contents: Data([1]))
        #expect(WebController.uniqueURL(in: dir, name: "notlar").lastPathComponent == "notlar (1)")
    }
}

struct MediaCacheClearTests {
    @Test func clearSparesOnlyTheNamedFolders() throws {
        let cache = MediaCache(root: FileManager.default.temporaryDirectory
            .appendingPathComponent("wb-clear-\(UUID().uuidString)", isDirectory: true))
        defer { cache.clear() }
        for id in ["a@c.us", "b@0", "c"] {
            let file = try #require(cache.prepareTarget(for: id, suggestedName: "x.jpeg"))
            try Data(repeating: 1, count: 5000).write(to: file)
            cache.markComplete(file)
        }
        #expect(cache.bytes >= 15000)
        cache.clear(except: [MediaCache.folderName(for: "b@0")])
        #expect(cache.existing(for: "a@c.us") == nil)
        #expect(cache.existing(for: "b@0") != nil)
        #expect(cache.existing(for: "c") == nil)
        cache.clear(except: [])
        #expect(cache.bytes == 0)
    }

    @Test func clearingAMissingCacheIsHarmless() {
        let cache = MediaCache(root: URL(fileURLWithPath: "/tmp/wb-none-\(UUID().uuidString)"))
        cache.clear(except: [])
        #expect(cache.bytes == 0)
    }
}

struct SaveAsWriteTests {
    private func folder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wb-save-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func writesNewAndReplacesExisting() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("a.jpeg"), dest = dir.appendingPathComponent("b.jpeg")
        try Data("one".utf8).write(to: source)
        #expect(WebController.write(source, to: dest))
        try Data("two".utf8).write(to: source)
        #expect(WebController.write(source, to: dest))
        #expect(try String(contentsOf: dest, encoding: .utf8) == "two")
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted() == ["a.jpeg", "b.jpeg"])
    }

    @Test func aMissingSourceKeepsTheFileItWouldReplace() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let dest = dir.appendingPathComponent("mine.jpeg")
        try Data("mine".utf8).write(to: dest)
        #expect(!WebController.write(dir.appendingPathComponent("gone.jpeg"), to: dest))
        #expect(try String(contentsOf: dest, encoding: .utf8) == "mine")
    }
}
