import Foundation
import Observation

/// What `VoiceRecorder` asks of WhatsApp Web's own recorder. Every call answers "ok" or a reason.
/// Demo mode and tests use fake ones.
struct VoiceRecorderPage {
    var start: @MainActor (_ chat: String) async -> String
    var pause: @MainActor () async -> String
    var resume: @MainActor () async -> String
    var send: @MainActor (_ chat: String, _ replyTo: String?) async -> String
    var cancel: @MainActor () async -> Void
}

/// Records one voice message for the open chat. WhatsApp Web's recorder does the work (Opus, waveform, upload,
/// the "recording audio…" line the other person sees); this only holds what the compose box shows.
@MainActor @Observable final class VoiceRecorder {
    enum Phase: Equatable { case idle, starting, recording, paused, sending }
    enum Failure: Equatable { case noPermission, notStarted, stopped, notSent, replyNotSent }

    /// WhatsApp throws shorter recordings away.
    static let minSeconds = 1

    private(set) var phase: Phase = .idle
    private(set) var seconds = 0
    /// How loud the microphone was, 0...1, newest last: the waveform in the bar. Empty if the page can't tell.
    private(set) var levels: [Double] = []
    static let maxLevels = 80
    /// The chat being recorded for; the page needs the exact title.
    private(set) var chat: String?
    private var chatKey: String?

    @ObservationIgnored var onFailure: (Failure) -> Void = { _ in }

    @ObservationIgnored private let page: VoiceRecorderPage
    @ObservationIgnored private let askPermission: @MainActor () async -> Bool
    /// Goes up when a recording ends, so an answer that arrives late is ignored.
    @ObservationIgnored private var round = 0
    /// Cancelled while sending (the app was locked): if the send fails, the recording goes too.
    @ObservationIgnored private var cancelAfterSend = false

    init(page: VoiceRecorderPage, askPermission: @escaping @MainActor () async -> Bool) {
        self.page = page
        self.askPermission = askPermission
    }

    var isActive: Bool { phase != .idle }
    var canSend: Bool { (phase == .recording || phase == .paused) && seconds >= Self.minSeconds }
    /// The page gets the microphone only when the user has just asked to record.
    var wantsMicrophone: Bool { phase == .starting }

    func isFor(title: String, key: String?) -> Bool {
        guard let chat, chat == title else { return false }
        guard let key, !key.isEmpty, let chatKey, !chatKey.isEmpty else { return true }
        return key == chatKey
    }

    func start(in title: String, key: String?) async {
        guard phase == .idle else { return }
        round += 1
        let mine = round
        phase = .starting
        seconds = 0
        levels = []
        chat = title
        chatKey = key
        guard await askPermission() else {
            if mine == round { end(.noPermission) }
            return
        }
        guard mine == round else { return }
        let outcome = await page.start(title)
        guard mine == round else { return } // cancelled meanwhile; the page cancels its own start
        if outcome == "ok" { phase = .recording } else { end(.notStarted) }
    }

    /// The recording stays and can go on later. One too short to keep is thrown away.
    func pause() async {
        switch phase {
        case .starting where seconds == 0: await cancel()
        case .recording where seconds < Self.minSeconds: await cancel()
        case .starting, .recording:
            let mine = round
            guard await page.pause() == "ok", mine == round else { return }
            if phase == .recording || phase == .starting { phase = .paused }
        case .idle, .paused, .sending: break
        }
    }

    func resume() async {
        guard phase == .paused else { return }
        let mine = round
        phase = .starting
        let outcome = await page.resume()
        guard mine == round, phase == .starting else { return }
        if outcome == "gone" { end(.stopped); return }
        phase = outcome == "ok" ? .recording : .paused
        if outcome != "ok" { onFailure(.notStarted) }
    }

    /// If it can't be sent, the recording is kept for another try.
    @discardableResult func send(replyTo: String?) async -> Bool {
        guard canSend, let chat else { return false }
        let mine = round
        phase = .sending
        let outcome = await page.send(chat, replyTo)
        guard mine == round else { return outcome == "ok" }
        if outcome == "ok" {
            end(nil)
            return true
        }
        if cancelAfterSend {
            end(.notSent)
            await page.cancel()
        } else if outcome == "gone" || outcome == "wrong-chat" {
            end(.stopped) // another chat is open; there is nothing left here to send
        } else {
            phase = .paused // the page paused it
            onFailure(outcome.hasPrefix("reply") ? .replyNotSent : .notSent)
        }
        return false
    }

    func cancel() async {
        guard isActive else { return }
        guard phase != .sending else { cancelAfterSend = true; return }
        end(nil)
        await page.cancel()
    }

    /// The caller is about to cancel it on the page.
    func forget() { if isActive { end(nil) } }

    /// The page is gone, and the recording with it.
    func pageLost() { if isActive { end(.stopped) } }

    /// What the page reports while its recorder is open: "recording", "paused" or "gone".
    func report(_ state: String, seconds: Int) {
        // While starting and sending, the call's own answer decides.
        guard phase == .recording || phase == .paused else { return }
        switch state {
        case "recording": phase = .recording
        case "paused": phase = .paused
        default: end(.stopped); return
        }
        if self.seconds != seconds { self.seconds = seconds }
    }

    /// Loudness (RMS, 0...1) measured on the page while it records. Only these numbers leave the page.
    func hear(_ loudness: [Double]) {
        guard phase == .recording, !loudness.isEmpty else { return }
        levels = (levels + loudness.map(Self.level)).suffix(Self.maxLevels)
    }

    /// Speech lies between about -50 and -12 dB.
    nonisolated static func level(_ rms: Double) -> Double {
        guard rms.isFinite, rms > 0 else { return 0 }
        return min(max((20 * log10(rms) + 50) / 38, 0), 1)
    }

    private func end(_ failure: Failure?) {
        round += 1
        phase = .idle
        seconds = 0
        levels = []
        chat = nil
        chatKey = nil
        cancelAfterSend = false
        if let failure { onFailure(failure) }
    }
}
