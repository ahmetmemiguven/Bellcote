import Foundation
import Testing
@testable import Bellcote

@MainActor private final class FakeAudio: VoiceAudio {
    var position: TimeInterval = 0
    var duration: TimeInterval = 0
    var hasFailed = false
    var playing = false
    var onEnd: (@MainActor () -> Void)?
    func play() { playing = true }
    func pause() { playing = false }
    func seek(to position: TimeInterval) { self.position = position }
}

@MainActor struct VoicePlayerTests {
    private let audio = FakeAudio()
    private let file = URL(fileURLWithPath: "/tmp/a.ogg")

    private func player() -> VoicePlayer { VoicePlayer { [audio] _ in audio } }

    private func settle(_ p: VoicePlayer) async {
        for _ in 0..<200 where p.phase == .loading { await Task.yield() }
    }

    @Test func playsPausesAndGoesOn() async {
        let p = player()
        var started: [String] = []
        p.onStart = { started.append($0) }
        p.toggle("a") { [file] in file }
        #expect(p.phase(of: "a") == .loading && p.phase(of: "b") == .idle)
        await settle(p)
        #expect(p.phase == .playing && audio.playing)
        p.tick()
        #expect(started.isEmpty) // nothing heard yet
        audio.duration = 10
        audio.position = 4
        p.tick()
        #expect(p.position == 4 && p.progress(of: "a", known: 9) == 0.4 && p.progress(of: "b", known: 9) == 0)
        p.toggle("a") { nil }
        #expect(p.phase == .paused && !audio.playing && p.position == 4)
        p.toggle("a") { nil }
        #expect(p.phase == .playing && audio.playing)
        #expect(started == ["a"]) // not again on resume
        audio.onEnd?()
        #expect(p.phase == .idle && p.messageID == nil)
    }

    @Test func aFileThatDoesNotArriveReportsAFailure() async {
        let p = player()
        var failures = 0, started = 0
        p.onFailure = { id, broken in if id == "a", !broken { failures += 1 } }
        p.onStart = { _ in started += 1 }
        p.toggle("a") { nil }
        await settle(p)
        #expect(failures == 1 && started == 0 && p.phase == .idle)
    }

    @Test func aBrokenFileReportsAFailure() async {
        let p = player()
        var failures = 0, started = 0
        p.onFailure = { id, broken in if id == "a", broken { failures += 1 } }
        p.onStart = { _ in started += 1 }
        p.toggle("a") { [file] in file }
        await settle(p)
        audio.hasFailed = true
        p.tick()
        #expect(failures == 1 && p.phase == .idle)
        #expect(started == 0) // the sender must not see "played"
    }

    @Test func aStoppedLoadNeverStartsPlaying() async {
        let p = player()
        var failures = 0
        p.onFailure = { _, _ in failures += 1 }
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        p.toggle("a") { [file] in for await _ in gate { break }; return file }
        await Task.yield()
        p.pause() // the popover closed while it was loading
        #expect(p.phase == .idle)
        open.yield()
        for _ in 0..<50 { await Task.yield() }
        #expect(p.phase == .idle && !audio.playing && failures == 0)
    }

    @Test func seekingBeforePlayingStartsThere() async {
        let p = player()
        p.seek("a", to: 0.5) { [file] in file }
        await settle(p)
        #expect(p.phase == .playing)
        p.seek("a", to: 0.25) { nil } // the length isn't known yet: kept for later
        audio.duration = 20
        p.tick()
        #expect(audio.position == 5)
        p.seek("a", to: 5) { nil } // past the end stays just inside
        #expect(audio.position == 19.9)
    }

    @Test func onlyAnotherMessageAbandonsALoad() async {
        let p = player()
        var abandoned = 0
        p.onAbandon = { abandoned += 1 }
        let never: @MainActor () async -> URL? = { try? await Task.sleep(for: .seconds(60)); return nil }
        p.toggle("a", load: never)
        p.toggle("a", load: never) // cancels; pressing again may still use that download
        p.toggle("a", load: never)
        #expect(abandoned == 0)
        p.toggle("b", load: never)
        #expect(abandoned == 1 && p.messageID == "b")
        p.stop()
    }

    @Test func clock() {
        #expect(VoicePlayer.clock(0) == "0:00")
        #expect(VoicePlayer.clock(7.9) == "0:07")
        #expect(VoicePlayer.clock(750) == "12:30")
        #expect(VoicePlayer.clock(3723) == "1:02:03")
        #expect(VoicePlayer.clock(.nan) == "0:00")
    }

    @Test func voiceFilesKeepTheirType() {
        let name = { WebController.cacheFileName(kind: .audio, mime: $0, date: Date()) }
        #expect(name("audio/ogg; codecs=opus").hasPrefix("WhatsApp Audio "))
        #expect(name("audio/ogg; codecs=opus").hasSuffix(".ogg"))
        #expect(name("").hasSuffix(".ogg"))
        #expect(name("audio/mpeg").hasSuffix(".mp3"))
        #expect(WebController.cacheFileName(kind: .video, mime: "video/mp4", date: Date()).hasSuffix(".mp4"))
    }

    @Test func theLengthIsParsed() {
        #expect(MessageMedia.parse(["mediaKind": "audio", "duration": 67])?.duration == 67)
        #expect(MessageMedia.parse(["mediaKind": "audio"])?.duration == 0)
        #expect(MessageMedia.parse(["mediaKind": "audio", "duration": -3])?.duration == 0)
    }
}
