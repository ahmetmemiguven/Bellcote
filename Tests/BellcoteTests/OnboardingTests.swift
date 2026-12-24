import AVFoundation
import Foundation
import Testing
@testable import Bellcote

struct OnboardingTests {
    private func freshDefaults() -> UserDefaults {
        let name = "OnboardingTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func firstLaunchShowsTheWelcome() {
        #expect(OnboardingPlan.mode(seenVersion: nil, currentVersion: "1.0", usedBefore: false) == .welcome)
        #expect(OnboardingPlan.mode(defaults: freshDefaults(), currentVersion: "1.0") == .welcome)
    }

    @Test func sameVersionShowsNothing() {
        let defaults = freshDefaults()
        OnboardingPlan.markSeen(defaults: defaults, version: "1.2")
        #expect(OnboardingPlan.mode(defaults: defaults, currentVersion: "1.2") == nil)
    }

    @Test func newVersionShowsWhatsNew() {
        let defaults = freshDefaults()
        OnboardingPlan.markSeen(defaults: defaults, version: "1.2")
        #expect(OnboardingPlan.mode(defaults: defaults, currentVersion: "1.3") == .whatsNew)
    }

    /// Updating from a version without the Welcome window: no seen version, but settings from earlier use.
    @Test func upgradeFromBeforeTheWelcomeShowsWhatsNew() {
        let defaults = freshDefaults()
        defaults.set(true, forKey: "systemNotifications")
        #expect(OnboardingPlan.mode(defaults: defaults, currentVersion: "1.0") == .whatsNew)
    }

    @Test func fileAccessIsAllowedInTheSandbox() {
        let defaults = freshDefaults()
        #expect(FileAccess.status(defaults: defaults, sandboxed: true) == .allowed)
        #expect(FileAccess.status(defaults: defaults, sandboxed: false) == .unknown)
        defaults.set(true, forKey: FileAccess.grantedKey)
        #expect(FileAccess.status(defaults: defaults, sandboxed: false) == .allowed)
    }

    @Test func fileAccessRequestRecordsTheAnswer() async {
        let defaults = freshDefaults()
        let folder = FileManager.default.temporaryDirectory
        #expect(await FileAccess.request(folder: folder, defaults: defaults) == .allowed)
        #expect(defaults.bool(forKey: FileAccess.grantedKey))
        let missing = folder.appendingPathComponent(UUID().uuidString)
        #expect(await FileAccess.request(folder: missing, defaults: defaults) == .denied)
        #expect(FileAccess.status(defaults: defaults, sandboxed: false) == .denied)
    }

    @Test func microphoneAccessFollowsTheSystemsAnswer() {
        #expect(MicrophoneAccess(.notDetermined) == .notAsked)
        #expect(MicrophoneAccess(.authorized) == .allowed)
        #expect(MicrophoneAccess(.denied) == .denied)
        #expect(MicrophoneAccess(.restricted) == .denied)
    }

    @Test func whatsNewHasItemsAndTestNotes() {
        #expect(!WhatsNew.items.isEmpty)
        #expect(!WhatsNew.testNotes.isEmpty)
    }
}

struct MenuBarIconTests {
    @Test func hiddenOnlyWhileTheMenuBarShows() {
        #expect(MenuBarIcon.isHidden(iconOnScreen: false, menuBarShown: true))
        #expect(!MenuBarIcon.isHidden(iconOnScreen: true, menuBarShown: true))
        #expect(!MenuBarIcon.isHidden(iconOnScreen: false, menuBarShown: false))
    }
}
