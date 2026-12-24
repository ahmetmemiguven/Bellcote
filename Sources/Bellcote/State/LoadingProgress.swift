import Foundation

/// Progress means: a new page load starts, WebKit's percentage rises, the page finishes, the WhatsApp
/// startup bar grows, or the startup text changes. A repeated value isn't progress. Without progress
/// for `stallAfter` seconds, or after a failure, the status stops and offers Retry.
struct LoadingProgress: Equatable {
    enum Stage: Equatable {
        case connecting
        case page
        case startup
        case chats
        case failed
    }

    static let stallAfter: TimeInterval = 20

    private(set) var stage: Stage = .connecting
    private(set) var percent: Int?
    private(set) var lastAdvance: Date
    private var startupText = ""
    private var startupBarSeen = false
    /// WebKit finished the page with all its scripts; until then its fraction is still worth watching.
    private var pageLoaded = false
    private var pageFraction = 0.0

    init(now: Date = .now) {
        lastAdvance = now
    }

    mutating func begin(at now: Date = .now) {
        stage = .connecting
        percent = nil
        startupText = ""
        startupBarSeen = false
        pageLoaded = false
        pageFraction = 0
        lastAdvance = now
    }

    mutating func pageProgress(_ fraction: Double, at now: Date = .now) {
        guard fraction.isFinite else { return }
        // The startup screen shows before WhatsApp's scripts are all there; on a slow network they are still arriving.
        if fraction > pageFraction {
            pageFraction = fraction
            if !pageLoaded, stage == .startup || stage == .chats { lastAdvance = now }
        }
        guard stage == .connecting || stage == .page else { return }
        let value = Self.clamp(Int((fraction * 100).rounded()))
        // WebKit reports ~10% as soon as the request is sent; that doesn't mean a response arrived.
        guard value > 10 else { return }
        if stage != .page || value > (percent ?? -1) {
            stage = .page
            percent = value
            lastAdvance = now
        }
    }

    mutating func pageFinished(at now: Date = .now) {
        pageLoaded = true
        guard stage == .connecting || stage == .page else { return }
        stage = .startup
        percent = nil
        lastAdvance = now
    }

    mutating func startupUpdate(percent newPercent: Int?, text: String, at now: Date = .now) {
        // The script can start before the page finishes loading; a visible startup screen means that stage.
        if stage == .connecting || stage == .page {
            stage = .startup
            percent = nil
            lastAdvance = now
        }
        guard stage == .startup || stage == .chats else { return }
        // The next screen: its text mentions loading chats, or the text changed after the bar started
        // filling. The new screen's bar starts over.
        if stage == .startup,
           Self.isChatsScreen(text) || (startupBarSeen && !startupText.isEmpty && text != startupText) {
            stage = .chats
            percent = nil
            lastAdvance = now
        }
        if let p = newPercent.map(Self.clamp), p > (percent ?? -1) {
            percent = p
            lastAdvance = now
            if stage == .startup && p > 0 { startupBarSeen = true }
        }
        if text != startupText {
            startupText = text
            lastAdvance = now
        }
    }

    /// The texts are in WhatsApp Web's own script (2026-12): "Loading your chats", or "Downloading messages: N%"
    /// and then "Organizing messages". A text change is checked too, in case they are reworded.
    static func isChatsScreen(_ text: String) -> Bool {
        let t = text.lowercased(with: Locale(identifier: "tr_TR"))
        let subject = ["sohbet", "mesaj", "chat", "message"].contains { t.contains($0) } // l10n:dom
        let loading = ["yüklen", "yüklü", "indiril", "eşitlen", "senkron", "loading", "download", "sync", "organiz"] // l10n:dom
            .contains { t.contains($0) }
        return subject && loading
    }

    mutating func fail(at now: Date = .now) {
        stage = .failed
        percent = nil
        lastAdvance = now
    }

    func isStalled(at now: Date = .now) -> Bool {
        stage == .failed || now.timeIntervalSince(lastAdvance) >= Self.stallAfter
    }

    /// Stalled, and starting over can't lose anything. Once the page is loaded, WhatsApp on its chats screen may
    /// be busy with a long first sync without showing progress; a reload would start that again. The text alone
    /// doesn't prove that: a page whose scripts never arrived says "Your messages are downloading" too (live, 2026-12).
    func mayRestart(at now: Date = .now) -> Bool {
        isStalled(at: now) && (stage != .chats || !pageLoaded)
    }

    var label: String {
        switch stage {
        case .connecting, .page: return String(localized: "Signing in…")
        case .startup: return (percent ?? 0) > 0 ? String(localized: "Signed in") : String(localized: "Signing in…")
        case .chats: return String(localized: "Loading chats")
        case .failed: return String(localized: "Couldn't connect to WhatsApp")
        }
    }

    var percentText: String? {
        if stage == .startup && percent == 0 { return nil }
        return percent.map { String(localized: "\($0)%", comment: "Loading percentage, e.g. 42%.") }
    }

    var stalledLabel: String {
        stage == .failed ? String(localized: "Couldn't connect to WhatsApp") : String(localized: "Slow connection")
    }

    func accessibilityLabel(stalled: Bool) -> String {
        if stalled { return stalledLabel }
        let base = label.replacingOccurrences(of: "…", with: "")
        guard let percent else { return base }
        return String(localized: "\(base), \(percent) percent", comment: "Accessibility label: loading stage, then the percentage.")
    }

    private static func clamp(_ value: Int) -> Int { min(100, max(0, value)) }
}
