import AppAccess
import AppKit
import Foundation

/// When the Welcome window opens by itself: the full welcome on the first launch, only What's New after
/// an update, and nothing once this version was seen.
enum OnboardingPlan {
    enum Mode: Equatable {
        /// First launch: what Bellcote is, what's new, the permissions and the provider's section.
        case welcome
        /// A new version: what's new and the provider's section. Of the permissions, only one that is new in this
        /// version (`WhatsNew.introducesMicrophone`).
        case whatsNew
    }

    static let seenVersionKey = "onboardingSeenVersion"

    /// Settings that only an earlier version can have written. Someone who updates from a version without
    /// the Welcome window has no seen version, but has used the app, so they get What's New, not the welcome.
    static let earlierUseKeys = ["lastChat", "systemNotifications", "animationCharacter", "glassDensityPercent",
                                 "notificationMode", "themeMode", "saveFolderPath"]

    static func mode(seenVersion: String?, currentVersion: String, usedBefore: Bool) -> Mode? {
        guard let seenVersion else { return usedBefore ? .whatsNew : .welcome }
        return seenVersion == currentVersion ? nil : .whatsNew
    }

    static func mode(defaults: UserDefaults, currentVersion: String = currentVersion) -> Mode? {
        mode(seenVersion: defaults.string(forKey: seenVersionKey), currentVersion: currentVersion,
             usedBefore: earlierUseKeys.contains { defaults.object(forKey: $0) != nil })
    }

    static func markSeen(defaults: UserDefaults, version: String = currentVersion) {
        defaults.set(version, forKey: seenVersionKey)
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    /// "What to Test" shows in beta builds (the access provider knows) and in debug builds.
    static func showsTestNotes(providerSaysTest: Bool) -> Bool {
        #if DEBUG
        return true
        #else
        return providerSaysTest
        #endif
    }
}

/// The notes in the Welcome window. Update them for every release, in line with CHANGELOG.md.
enum WhatsNew {
    struct Item: Identifiable {
        let symbol: String
        let title: String
        let detail: String
        var id: String { symbol + title }
    }

    /// True only in the first version that uses the microphone (1.1.0), so people who update see that permission too.
    static let introducesMicrophone = false

    static var items: [Item] {
        [
            Item(symbol: "drop",
                 title: String(localized: "Glass in the menu bar", comment: "What's New item title."),
                 detail: String(localized: "The icon sits in clear glass. New senders fly in as a drop, and the popover pours out of the icon.")),
            Item(symbol: "person.crop.circle",
                 title: String(localized: "Your chat is the header", comment: "What's New item title."),
                 detail: String(localized: "The open chat leads the strip with its name and ×, and messages run under it edge to edge.")),
            Item(symbol: "face.smiling",
                 title: String(localized: "Reply and react in one place", comment: "What's New item title."),
                 detail: String(localized: "Rest the pointer on a message: one small glass capsule holds both, with the emojis right below.")),
            Item(symbol: "arrow.down.circle",
                 title: String(localized: "Back to the latest", comment: "What's New item title."),
                 detail: String(localized: "Scroll up and a button counts the new messages and takes you back. A small pill shows the day.")),
            Item(symbol: "scroll",
                 title: String(localized: "Smoother chats", comment: "What's New item title."),
                 detail: String(localized: "Switching chats and loading older messages no longer stutters or jumps.")),
        ]
    }

    /// Shown only in beta builds (`OnboardingPlan.showsTestNotes`).
    static var testNotes: [String] {
        [
            String(localized: "Allow notifications and file access here, then check that a banner appears and a saved photo lands in the folder."),
            String(localized: "Switch between a few long chats and scroll up through older messages. Does anything jump or stall?"),
            String(localized: "Keep Bellcote running for a day, with sleep and a locked screen in between. Do your chats still show up in the strip?"),
            String(localized: "Turn Bellcote off in System Settings → Menu Bar, then open it again from Applications. Does it tell you how to bring the icon back?"),
            String(localized: "Something wrong? Choose Copy Diagnostic Info from the icon's right-click menu and paste it into your feedback."),
        ]
    }
}

/// Whether Bellcote may save into the save folder. A sandboxed build with Downloads access never asks.
/// Otherwise macOS asks the first time Bellcote touches Downloads (or another protected folder). Reading that answer without triggering the prompt isn't possible, so it is kept here.
enum FileAccess {
    enum Status: Equatable {
        case unknown
        case allowed
        case denied
    }

    static let grantedKey = "fileAccessGranted"

    static var isSandboxed: Bool {
        ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    }

    static func status(defaults: UserDefaults, sandboxed: Bool = isSandboxed) -> Status {
        if sandboxed { return .allowed }
        // Not asked yet, or the answer it got (true or false).
        guard let granted = defaults.object(forKey: grantedKey) as? Bool else { return .unknown }
        return granted ? .allowed : .denied
    }

    /// Lists the folder, which makes macOS ask for access if it hasn't yet. The call waits for the answer.
    static func request(folder: URL, defaults: UserDefaults) async -> Status {
        let ok = await Task.detached(priority: .userInitiated) {
            (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) != nil
        }.value
        defaults.set(ok, forKey: grantedKey)
        return ok ? .allowed : .denied
    }

    static let systemSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!
}

/// The folder picker for saved files, used by Settings and the Welcome window.
@MainActor enum SaveFolderPicker {
    static func present(state: AppState, onChosen: (() -> Void)? = nil) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = state.saveFolder
        panel.prompt = String(localized: "Choose")
        panel.message = String(localized: "Choose the folder for saved photos, videos and documents")
        // The panel can run in another process; keep the popover open while it's up (a counted hold, so it
        // can overlap the file picker's), and above it, since the popover floats over normal windows.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        let release = PopoverHold.begin()
        panel.begin { result in
            release()
            guard result == .OK, let url = panel.url else { return }
            state.chooseSaveFolder(url)
            // A folder picked in the panel is one macOS lets Bellcote use.
            UserDefaults.standard.set(true, forKey: FileAccess.grantedKey)
            onChosen?()
        }
    }
}

/// Bellcote has no Dock icon, so a hidden menu bar icon leaves no way in except opening the app again.
/// macOS 26 lets the user turn an app's icon off under System Settings → Menu Bar, and a full menu bar
/// hides icons behind the camera notch.
enum MenuBarIcon {
    /// The Menu Bar page of System Settings (the Control Center extension in macOS 26).
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!

    /// Whether the icon is hidden. While the menu bar itself is hidden (auto-hide, full screen) every icon
    /// is out of sight, so that says nothing about Bellcote's.
    static func isHidden(iconOnScreen: Bool, menuBarShown: Bool) -> Bool {
        menuBarShown && !iconOnScreen
    }
}
