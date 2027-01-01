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

    @MainActor @Test func chosenFolderSurvivesARelaunch() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let a = try tempDir("A")
        AppState(defaults: defaults).chooseSaveFolder(a)
        #expect(same(await AppState(defaults: defaults).refreshSaveFolder(), a))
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

    @MainActor @Test func existingPathGetsABookmarkAtLaunch() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let a = try tempDir("A")
        defaults.set(a.path, forKey: "saveFolderPath")      // settings from before bookmarks existed
        await AppState(defaults: defaults).refreshSaveFolder()
        #expect(defaults.data(forKey: "saveFolderBookmark") != nil)
        let b = a.deletingLastPathComponent().appendingPathComponent("B", isDirectory: true)
        try FileManager.default.moveItem(at: a, to: b)
        let state = AppState(defaults: defaults)
        #expect(same(await state.refreshSaveFolder(), b))
        #expect(same(URL(fileURLWithPath: try #require(state.saveFolderPath)), b))
    }

    @MainActor @Test func saveFolderIsNotResolvedOnEveryRead() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let state = AppState(defaults: defaults)
        state.chooseSaveFolder(try tempDir("A"))
        // Counts only this test's reads; others run at the same time.
        SaveFolder.$onResolve.withValue({ Issue.record("the bookmark was resolved again") }) {
            for _ in 0..<5 { _ = state.saveFolder }
        }
    }

    @MainActor @Test func aFolderThatDisappearsIsReportedAndComesBack() async throws {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let a = try tempDir("A")
        state.chooseSaveFolder(a)
        try FileManager.default.removeItem(at: a)
        #expect(await state.refreshSaveFolder() == SaveFolder.downloads)
        #expect(state.saveFolderMissing)
        #expect(state.saveFolderPath != nil) // still chosen
        try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
        #expect(same(await state.refreshSaveFolder(), a))
        #expect(!state.saveFolderMissing)
    }

    /// A network volume that went away: saving gives up, and repeated checks don't pile up blocked threads.
    @MainActor @Test func aSilentVolumeIsAskedOnceAndSavingGivesUp() async throws {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let a = try tempDir("A")
        state.chooseSaveFolder(a)
        let gate = DispatchSemaphore(value: 0), asked = Counter()
        state.checkFolder = { path, bookmark in
            asked.add()
            gate.wait()
            return SaveFolder.check(path: path, bookmark: bookmark)
        }
        for _ in 0..<5 { #expect(await state.saveFolderForSaving(within: .milliseconds(20)) == .silent(name: "A")) }
        let late = Task { await state.refreshSaveFolder() }
        await Task.yield()
        for _ in 0..<10 { gate.signal() }
        #expect(same(await late.value, a))
        #expect(asked.value == 1)
        #expect(same(try #require(await state.saveFolderForSaving().url), a)) // asked again once it answered
        #expect(asked.value == 2)
    }

    @MainActor @Test func aFolderChosenWhileTheOldOneIsSilentIsUsed() async throws {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let dead = try tempDir("Dead"), good = try tempDir("Good")
        state.chooseSaveFolder(dead)
        let gate = DispatchSemaphore(value: 0)
        defer { gate.signal() }
        state.checkFolder = { path, bookmark in
            if path == dead.path { gate.wait() }
            return SaveFolder.check(path: path, bookmark: bookmark)
        }
        let saving = Task { await state.saveFolderForSaving(within: .seconds(1)) }
        try await Task.sleep(for: .milliseconds(50))
        state.chooseSaveFolder(good)
        #expect(same(try #require(await saving.value.url), good))
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func add() { lock.withLock { count += 1 } }
        var value: Int { lock.withLock { count } }
    }
}
