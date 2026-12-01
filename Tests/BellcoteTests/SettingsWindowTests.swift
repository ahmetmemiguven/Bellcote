import Foundation
import Testing
@testable import Bellcote

struct SettingsWindowTests {
    private func freshDefaults() -> (UserDefaults, String) {
        let name = "SettingsWindowTests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    // MARK: Categories

    @Test func categoriesCoverTheNewFeatures() {
        let all = SettingsCategory.allCases
        #expect(SettingsCategory.settings == [.appearance, .notifications, .chatsMedia, .keyboard, .account])
        #expect(SettingsCategory.help == [.guide, .about])
        #expect(Set(all.map(\.title)).count == all.count)
    }

    @Test func providerPageShowsOnlyWhenTheProviderHasOne() {
        #expect(!SettingsCategory.settings.contains(.provider))
        #expect(SettingsCategory.providerSection(hasProviderPage: false).isEmpty) // default provider
        #expect(SettingsCategory.providerSection(hasProviderPage: true) == [.provider])
    }

    // MARK: Save folder

    @Test func saveFolderFallsBackToDownloads() {
        #expect(SaveFolder.resolve(path: nil, bookmark: nil) == SaveFolder.downloads)
        #expect(SaveFolder.resolve(path: "", bookmark: nil) == SaveFolder.downloads)
        #expect(SaveFolder.resolve(path: "/yok/boyle/bir/klasor", bookmark: nil, isDirectory: { _ in false }) == SaveFolder.downloads)
        let chosen = SaveFolder.resolve(path: "/Users/x/Fotoğraflar", bookmark: nil, isDirectory: { _ in true })
        #expect(chosen.path == "/Users/x/Fotoğraflar")
    }

    @Test func saveMenuTitleNamesTheFolder() {
        #expect(SaveFolder.menuTitle(for: SaveFolder.downloads) == "Save to Downloads")
        let other = URL(fileURLWithPath: "/Users/x/Fotoğraflar", isDirectory: true)
        #expect(SaveFolder.menuTitle(for: other) == "Save to “Fotoğraflar” Folder")
        #expect(SaveFolder.displayName(for: SaveFolder.downloads) == "Downloads")
    }

    @Test @MainActor func saveFolderPersistsAndClears() {
        let (defaults, name) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let state = AppState(defaults: defaults)
        #expect(state.saveFolderPath == nil)
        #expect(state.saveFolder == SaveFolder.downloads)

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wb-save-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        state.saveFolderPath = dir.path
        #expect(AppState(defaults: defaults).saveFolderPath == dir.path)
        #expect(state.saveFolder.standardizedFileURL.path == dir.standardizedFileURL.path)

        state.saveFolderPath = nil
        #expect(AppState(defaults: defaults).saveFolderPath == nil)
    }

    @Test func copyLandsInTheChosenFolder() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("wb-copy-\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent("hedef", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let source = root.appendingPathComponent("foto.jpg")
        try Data([1, 2, 3]).write(to: source)

        let first = await WebController.copy(source, to: folder)
        let second = await WebController.copy(source, to: folder)
        #expect(first?.lastPathComponent == "foto.jpg")
        #expect(second?.lastPathComponent == "foto (1).jpg")
        #expect(first?.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path)
    }

    // MARK: Loading progress

    @Test @MainActor func loadingPercentIsOnByDefaultAndPersists() {
        let (defaults, name) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let state = AppState(defaults: defaults)
        #expect(state.showsLoadingPercent)
        state.showsLoadingPercent = false
        #expect(!AppState(defaults: defaults).showsLoadingPercent)
    }

    @Test @MainActor func pauseWhenAwayIsOnByDefaultAndPersists() {
        let (defaults, name) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let state = AppState(defaults: defaults)
        #expect(state.pausesWhenAway)
        state.pausesWhenAway = false
        #expect(!AppState(defaults: defaults).pausesWhenAway)
    }

    // MARK: Keyboard

    @Test func shortcutReferenceIsComplete() {
        let items = ShortcutReference.popover
        #expect(!items.isEmpty)
        #expect(Set(items.map(\.keys)).count == items.count)
        #expect(items.allSatisfy { !$0.action.isEmpty })
        #expect(items.contains { $0.keys.contains("⌘\(KeyboardNav.maxDigit)") })
        #expect(items.contains { $0.keys == "Esc" })
    }

    @Test @MainActor func shortcutUnavailableIsNotPersisted() {
        let (defaults, name) = freshDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let state = AppState(defaults: defaults)
        state.globalShortcutUnavailable = true
        #expect(!AppState(defaults: defaults).globalShortcutUnavailable)
    }
}
