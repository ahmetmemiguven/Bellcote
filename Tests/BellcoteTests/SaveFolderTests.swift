import Foundation
import Testing
@testable import Bellcote

struct SaveFolderTests {
    private func tempDir(_ name: String) throws -> URL {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = base.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func same(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL.resolvingSymlinksInPath().path == b.standardizedFileURL.resolvingSymlinksInPath().path
    }

    @Test func bookmarkResolvesToTheChosenFolder() throws {
        let a = try tempDir("A")
        let bookmark = try #require(SaveFolder.makeBookmark(for: a))
        #expect(same(SaveFolder.resolve(path: nil, bookmark: bookmark), a))
    }

    @Test func bookmarkFollowsAMovedFolder() throws {
        let a = try tempDir("A")
        let bookmark = try #require(SaveFolder.makeBookmark(for: a))
        let b = a.deletingLastPathComponent().appendingPathComponent("B", isDirectory: true)
        try FileManager.default.moveItem(at: a, to: b)
        #expect(same(SaveFolder.resolve(path: a.path, bookmark: bookmark), b))
    }

    @Test func pathWithoutBookmarkStillResolves() throws {
        let a = try tempDir("A")
        #expect(same(SaveFolder.resolve(path: a.path, bookmark: nil), a))
    }

    @Test func deletedFolderFallsBackToDownloads() throws {
        let a = try tempDir("A")
        let bookmark = try #require(SaveFolder.makeBookmark(for: a))
        try FileManager.default.removeItem(at: a)
        #expect(SaveFolder.resolve(path: a.path, bookmark: bookmark) == SaveFolder.downloads)
    }

    @MainActor @Test func choosingDownloadsClearsBothKeys() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let state = AppState(defaults: defaults)
        state.chooseSaveFolder(try tempDir("A"))
        #expect(defaults.string(forKey: "saveFolderPath") != nil)
        #expect(defaults.data(forKey: "saveFolderBookmark") != nil)
        state.chooseSaveFolder(nil)
        #expect(defaults.object(forKey: "saveFolderPath") == nil)
        #expect(defaults.object(forKey: "saveFolderBookmark") == nil)
    }

    @MainActor @Test func chosenFolderSurvivesARelaunch() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let a = try tempDir("A")
        AppState(defaults: defaults).chooseSaveFolder(a)
        #expect(same(AppState(defaults: defaults).saveFolder, a))
    }

    @Test func folderMovedToTheTrashFallsBackToDownloads() throws {
        let a = try FileManager.default.url(for: .desktopDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            .appendingPathComponent("BellcoteTrashTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
        let bookmark = try #require(SaveFolder.makeBookmark(for: a))
        var trashed: NSURL?
        try FileManager.default.trashItem(at: a, resultingItemURL: &trashed)
        defer { if let t = trashed as URL? { try? FileManager.default.removeItem(at: t) } }
        #expect(SaveFolder.resolve(path: a.path, bookmark: bookmark) == SaveFolder.downloads)
    }

    @MainActor @Test func existingPathGetsABookmarkAtLaunch() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let a = try tempDir("A")
        defaults.set(a.path, forKey: "saveFolderPath")      // settings from before bookmarks existed
        _ = AppState(defaults: defaults)
        #expect(defaults.data(forKey: "saveFolderBookmark") != nil)
        let b = a.deletingLastPathComponent().appendingPathComponent("B", isDirectory: true)
        try FileManager.default.moveItem(at: a, to: b)
        #expect(same(AppState(defaults: defaults).saveFolder, b))
    }

    @MainActor @Test func saveFolderIsNotResolvedOnEveryRead() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let state = AppState(defaults: defaults)
        state.chooseSaveFolder(try tempDir("A"))
        let before = SaveFolder.bookmarkResolutions
        for _ in 0..<5 { _ = state.saveFolder }
        #expect(SaveFolder.bookmarkResolutions == before)
    }
}
