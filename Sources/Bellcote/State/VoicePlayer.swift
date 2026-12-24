import AVFoundation
import Observation

/// What `VoicePlayer` needs from an audio player; tests use a fake one.
@MainActor protocol VoiceAudio: AnyObject {
    var position: TimeInterval { get }
    /// 0 until known.
    var duration: TimeInterval { get }
    var hasFailed: Bool { get }
    func play()
    func pause()
    func seek(to position: TimeInterval)
    /// Called once each time playback reaches the end.
    var onEnd: (@MainActor () -> Void)? { get set }
}

/// Plays one voice message at a time. The page only hands over the file; the sound comes from here, so
/// nothing shows up in Now Playing as "WhatsApp".
@MainActor @Observable final class VoicePlayer {
    enum Phase: Equatable { case idle, loading, playing, paused }

    private(set) var messageID: String?
    private(set) var phase: Phase = .idle
    private(set) var position: TimeInterval = 0
    /// The file's own length; 0 until known.
    private(set) var duration: TimeInterval = 0

    /// The message can really be heard: its position moved. Once per playback, not on resume.
    @ObservationIgnored var onStart: (String) -> Void = { _ in }
    /// The file didn't arrive, or (`broken`) it arrived and doesn't play.
    @ObservationIgnored var onFailure: (_ id: String, _ broken: Bool) -> Void = { _, _ in }
    /// Another message was started while this one was still loading, which would keep the new one waiting.
    @ObservationIgnored var onAbandon: () -> Void = {}

    /// False while a voice message is being recorded: the microphone would pick the sound up.
    @ObservationIgnored var mayPlay: () -> Bool = { true }

    @ObservationIgnored private let makeAudio: @MainActor (URL) -> VoiceAudio
    @ObservationIgnored private var audio: VoiceAudio?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var ticker: Timer?
    /// Where to start once the file is there, as a share of the length (the bar was clicked before playing).
    @ObservationIgnored private var startFraction: Double = 0
    @ObservationIgnored private var reportedStart = false

    init(makeAudio: @escaping @MainActor (URL) -> VoiceAudio = { FileVoiceAudio(url: $0) }) {
        self.makeAudio = makeAudio
    }

    func phase(of id: String) -> Phase { id == messageID ? phase : .idle }

    /// 0…1; `known` is the length WhatsApp shows, used until the file's own is there.
    func progress(of id: String, known: TimeInterval) -> Double {
        guard id == messageID else { return 0 }
        let total = duration > 0 ? duration : known
        return total > 0 ? min(1, max(0, position / total)) : 0
    }

    /// Play, pause or go on. A second press while the file is still loading cancels.
    func toggle(_ id: String, load: @escaping @MainActor () async -> URL?) {
        guard id == messageID else { start(id, at: 0, load: load); return }
        switch phase {
        case .playing: pause()
        case .paused:
            guard mayPlay() else { return }
            audio?.play()
            phase = .playing
            startTicker()
        case .loading: stop()
        case .idle: start(id, at: 0, load: load)
        }
    }

    /// Moves to a share of the length; a message that isn't playing yet starts there.
    func seek(_ id: String, to fraction: Double, load: @escaping @MainActor () async -> URL?) {
        let fraction = min(1, max(0, fraction))
        guard id == messageID, phase != .idle else { start(id, at: fraction, load: load); return }
        guard phase != .loading, let audio else { startFraction = fraction; return }
        guard duration > 0 else { startFraction = fraction; return }
        // The very end would finish at once.
        position = min(fraction * duration, max(0, duration - 0.1))
        audio.seek(to: position)
    }

    func pause() {
        if phase == .loading { stop(); return }
        guard phase == .playing else { return }
        audio?.pause()
        phase = .paused
        stopTicker()
    }

    func stop() {
        loadTask?.cancel()
        loadTask = nil
        stopTicker()
        audio?.onEnd = nil
        audio?.pause()
        audio = nil
        messageID = nil
        phase = .idle
        position = 0
        duration = 0
        startFraction = 0
        reportedStart = false
    }

    private func start(_ id: String, at fraction: Double, load: @escaping @MainActor () async -> URL?) {
        guard mayPlay() else { return }
        if phase == .loading, id != messageID { onAbandon() }
        stop()
        messageID = id
        phase = .loading
        startFraction = fraction
        loadTask = Task { [weak self] in
            let url = await load()
            guard let self, !Task.isCancelled else { return }
            guard let url else { self.fail(broken: false); return }
            self.begin(url)
        }
    }

    private func begin(_ url: URL) {
        let audio = makeAudio(url)
        self.audio = audio
        audio.onEnd = { [weak self] in self?.stop() }
        phase = .playing
        audio.play()
        startTicker()
    }

    private func fail(broken: Bool) {
        let id = messageID ?? ""
        stop()
        onFailure(id, broken)
    }

    private func startTicker() {
        stopTicker()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common) // also while the chat scrolls
        ticker = timer
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    func tick() {
        guard let audio, phase == .playing else { return }
        if audio.hasFailed { fail(broken: true); return }
        if duration == 0, audio.duration > 0 {
            duration = audio.duration
            if startFraction > 0, let id = messageID {
                let fraction = startFraction
                startFraction = 0
                seek(id, to: fraction, load: { nil })
                return
            }
        }
        position = audio.position
        if !reportedStart, position > 0, let id = messageID {
            reportedStart = true
            onStart(id)
        }
    }

    /// "0:07", "12:30", "1:02:03".
    nonisolated static func clock(_ seconds: TimeInterval) -> String {
        let s = seconds.isFinite ? max(0, Int(seconds.rounded(.down))) : 0
        let tail = String(format: "%02d", s % 60)
        return s < 3600 ? "\(s / 60):\(tail)" : "\(s / 3600):" + String(format: "%02d", s / 60 % 60) + ":\(tail)"
    }
}

/// AVPlayer, not AVAudioPlayer: WhatsApp's voice messages are Ogg Opus, which AVAudioPlayer opens but doesn't
/// play (macOS 26).
@MainActor final class FileVoiceAudio: VoiceAudio {
    var onEnd: (@MainActor () -> Void)?
    private let player: AVPlayer
    private var endObserver: NSObjectProtocol?

    init(url: URL) {
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onEnd?() }
        }
    }

    isolated deinit {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    var position: TimeInterval { Self.seconds(player.currentTime()) }
    var duration: TimeInterval { Self.seconds(player.currentItem?.duration ?? .zero) }
    var hasFailed: Bool { player.currentItem?.status == .failed }
    func play() { player.play() }
    func pause() { player.pause() }
    func seek(to position: TimeInterval) {
        player.seek(to: CMTime(seconds: position, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private static func seconds(_ time: CMTime) -> TimeInterval {
        time.isNumeric ? max(0, time.seconds) : 0
    }
}
