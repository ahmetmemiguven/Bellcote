import Foundation
import Testing
@testable import Bellcote

struct LoadingProgressTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1_000)
    private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    @Test func startsConnectingAndNotStalled() {
        let p = LoadingProgress(now: t0)
        #expect(p.stage == .connecting)
        #expect(p.percent == nil)
        #expect(!p.isStalled(at: at(5)))
    }

    @Test func stallsAfterTwentySecondsWithoutProgress() {
        let p = LoadingProgress(now: t0)
        #expect(!p.isStalled(at: at(LoadingProgress.stallAfter - 1)))
        #expect(p.isStalled(at: at(LoadingProgress.stallAfter)))
    }

    @Test func onlyAStalledLoadBeforeTheChatsScreenMayRestart() {
        var p = LoadingProgress(now: t0)
        #expect(!p.mayRestart(at: at(5)))
        #expect(p.mayRestart(at: at(20)))
        p.pageFinished(at: at(21))
        #expect(p.mayRestart(at: at(41)))
        // A long first sync shows no progress for a while; a restart would begin it again.
        p.startupUpdate(percent: nil, text: "Organizing messages", at: at(42))
        #expect(p.stage == .chats)
        #expect(!p.mayRestart(at: at(600)))
        p.fail(at: at(601))
        #expect(p.mayRestart(at: at(601)))
    }

    /// Live (2026-12): eight scripts never arrived, WebKit never finished the page, and it said "Mesajlarınız indiriliyor".
    @Test func aPageWhoseScriptsNeverArrivedMayRestartWhateverItSays() {
        var p = LoadingProgress(now: t0)
        p.pageProgress(0.3, at: at(1))
        p.startupUpdate(percent: 0, text: "Mesajlarınız indiriliyor.", at: at(3)) // l10n:dom
        #expect(p.stage == .chats)
        #expect(p.mayRestart(at: at(23)))
        // Bytes that still arrive are progress, so a slow download isn't cut off.
        p.pageProgress(0.5, at: at(20))
        #expect(!p.isStalled(at: at(39)))
        p.pageProgress(0.5, at: at(35))
        #expect(p.mayRestart(at: at(40)))
        p.pageFinished(at: at(41))
        #expect(!p.mayRestart(at: at(600)))
    }

    @Test func whatsAppsOwnSyncTextsAreTheChatsScreen() {
        for text in ["Loading your chats", "Loading your chats [42%]", "Downloading messages: 7%", "Organizing messages",
                     "Your messages are downloading"] {
            #expect(LoadingProgress.isChatsScreen(text), "\(text)")
        }
        #expect(!LoadingProgress.isChatsScreen("WhatsApp"))
        #expect(!LoadingProgress.isChatsScreen("Connecting…"))
    }

    @Test func pageProgressAdvancesOnlyWhenItGrows() {
        var p = LoadingProgress(now: t0)
        p.pageProgress(0.1, at: at(1)) // WebKit's first 10% is not progress
        #expect(p.stage == .connecting)
        p.pageProgress(0.4, at: at(2))
        #expect(p.stage == .page)
        #expect(p.percent == 40)
        p.pageProgress(0.4, at: at(15))
        #expect(p.lastAdvance == at(2))
        #expect(p.isStalled(at: at(22)))
        p.pageProgress(0.7, at: at(23))
        #expect(!p.isStalled(at: at(24)))
        #expect(p.percent == 70)
    }

    @Test func pageFinishedMovesToStartup() {
        var p = LoadingProgress(now: t0)
        p.pageProgress(0.9, at: at(1))
        p.pageFinished(at: at(2))
        #expect(p.stage == .startup)
        #expect(p.percent == nil)
        p.pageProgress(1.0, at: at(3)) // WebKit's percentage after the page finished is ignored
        #expect(p.percent == nil)
        #expect(p.lastAdvance == at(2))
    }

    @Test func startupBarAndTextCountAsProgress() {
        var p = LoadingProgress(now: t0)
        p.pageFinished(at: at(1))
        p.startupUpdate(percent: 12, text: "WhatsApp", at: at(2))
        #expect(p.percent == 12)
        #expect(p.lastAdvance == at(2))
        p.startupUpdate(percent: 12, text: "WhatsApp", at: at(10))
        #expect(p.lastAdvance == at(2))
        p.startupUpdate(percent: 12, text: "Sohbetleriniz yükleniyor", at: at(12))
        #expect(p.lastAdvance == at(12))
        p.startupUpdate(percent: 150, text: "Sohbetleriniz yükleniyor", at: at(13))
        #expect(p.percent == 100)
        // The bar can go back (a new stage): the percentage doesn't drop and it isn't progress.
        p.startupUpdate(percent: 5, text: "Sohbetleriniz yükleniyor", at: at(14))
        #expect(p.percent == 100)
        #expect(p.lastAdvance == at(13))
    }

    @Test func startupUpdateBeforePageFinishMovesToStartup() {
        var p = LoadingProgress(now: t0)
        p.startupUpdate(percent: nil, text: "", at: at(1))
        #expect(p.stage == .startup)
        #expect(p.label == "Signing in…")
        #expect(p.percentText == nil)
    }

    @Test func labelsFollowStageAndPercent() {
        var p = LoadingProgress(now: t0)
        #expect(p.label == "Signing in…")
        #expect(p.percentText == nil)
        p.pageProgress(0.5, at: at(1))
        #expect(p.label == "Signing in…")
        #expect(p.percentText == "50%")
        // First launch screen, empty bar: still logging in.
        p.pageFinished(at: at(2))
        #expect(p.label == "Signing in…")
        #expect(p.percentText == nil)
        p.startupUpdate(percent: 0, text: "WhatsApp\nUçtan uca şifrelenmiş", at: at(3))
        #expect(p.label == "Signing in…")
        #expect(p.percentText == nil)
        // Bar filling: login succeeded.
        p.startupUpdate(percent: 30, text: "WhatsApp\nUçtan uca şifrelenmiş", at: at(4))
        #expect(p.stage == .startup)
        #expect(p.label == "Signed in")
        #expect(p.percentText == "30%")
        // Next screen: loading chats, the bar starts over.
        p.startupUpdate(percent: nil, text: "Sohbetleriniz yükleniyor", at: at(5))
        #expect(p.stage == .chats)
        #expect(p.label == "Loading chats")
        #expect(p.percentText == nil)
        p.startupUpdate(percent: 8, text: "Sohbetleriniz yükleniyor", at: at(6))
        #expect(p.percentText == "8%")
    }

    @Test func unknownTextChangeAfterBarFillsMeansNextScreen() {
        var p = LoadingProgress(now: t0)
        p.pageFinished(at: at(1))
        p.startupUpdate(percent: nil, text: "WhatsApp", at: at(2))
        p.startupUpdate(percent: nil, text: "WhatsApp ", at: at(3))
        #expect(p.stage == .startup)
        p.startupUpdate(percent: 60, text: "WhatsApp ", at: at(4))
        p.startupUpdate(percent: 100, text: "Cargando", at: at(5))
        #expect(p.stage == .chats)
    }

    @Test func reloadStartsTheFirstScreenOver() {
        var p = LoadingProgress(now: t0)
        p.pageFinished(at: at(1))
        p.startupUpdate(percent: 40, text: "WhatsApp", at: at(2))
        p.startupUpdate(percent: 10, text: "Sohbetleriniz yükleniyor", at: at(3))
        #expect(p.stage == .chats)
        p.begin(at: at(4))
        p.pageFinished(at: at(5))
        p.startupUpdate(percent: nil, text: "WhatsApp\nUçtan uca şifrelenmiş", at: at(6))
        #expect(p.stage == .startup)
        #expect(p.label == "Signing in…")
        p.startupUpdate(percent: 20, text: "WhatsApp\nUçtan uca şifrelenmiş", at: at(7))
        #expect(p.stage == .startup)
        #expect(p.label == "Signed in")
    }

    @Test func chatsScreenTextDetection() {
        #expect(LoadingProgress.isChatsScreen("Sohbetleriniz yükleniyor [42%]"))
        #expect(LoadingProgress.isChatsScreen("Loading your chats"))
        #expect(LoadingProgress.isChatsScreen("MESAJLAR EŞİTLENİYOR"))
        #expect(!LoadingProgress.isChatsScreen("WhatsApp\nUçtan uca şifrelenmiş"))
        #expect(!LoadingProgress.isChatsScreen(""))
    }

    @Test func failureStallsImmediatelyAndBeginResets() {
        var p = LoadingProgress(now: t0)
        p.fail(at: at(1))
        #expect(p.isStalled(at: at(1)))
        #expect(p.stalledLabel == "Couldn't connect to WhatsApp")
        p.startupUpdate(percent: 50, text: "x", at: at(2))
        #expect(p.stage == .failed)
        p.begin(at: at(3))
        #expect(p.stage == .connecting)
        #expect(!p.isStalled(at: at(4)))
        #expect(p.stalledLabel == "Slow connection")
    }

    @Test func accessibilityLabelIncludesPercent() {
        var p = LoadingProgress(now: t0)
        p.pageProgress(0.42, at: at(1))
        #expect(p.accessibilityLabel(stalled: false) == "Signing in, 42 percent")
        #expect(p.accessibilityLabel(stalled: true) == "Slow connection")
    }

    @Test func animationFollowsCharacterAndReduceMotion() {
        #expect(LoadingAnimation.style(.a, reduceMotion: false) == .shimmer)
        #expect(LoadingAnimation.style(.b, reduceMotion: false) == .breathe)
        #expect(LoadingAnimation.style(.a, reduceMotion: true) == .none)
        #expect(LoadingAnimation.style(.b, reduceMotion: true) == .none)
    }
}
