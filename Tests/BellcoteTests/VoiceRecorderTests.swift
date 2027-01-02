import Foundation
import Testing
@testable import Bellcote

@MainActor private final class FakeRecorderPage {
    var calls: [String] = []
    var answers: [String: String] = [:]
    /// While set, `start` waits for `release()`.
    var holdStart = false
    private var waiting: CheckedContinuation<Void, Never>?

    func release() { waiting?.resume(); waiting = nil }
    var isWaiting: Bool { waiting != nil }

    private func answer(_ call: String) -> String {
        calls.append(call)
        return answers[call] ?? "ok"
    }

    var page: VoiceRecorderPage {
        VoiceRecorderPage(
            start: { _ in
                let result = self.answer("start")
                if self.holdStart { await withCheckedContinuation { self.waiting = $0 } }
                return result
            },
            pause: { self.answer("pause") },
            resume: { self.answer("resume") },
            send: { chat, reply in
                self.calls.append("send \(chat) \(reply ?? "-")")
                return self.answers["send"] ?? "ok"
            },
            cancel: { _ = self.answer("cancel") })
    }
}

@MainActor struct VoiceRecorderTests {
    private let fake = FakeRecorderPage()

    private func recorder(allowed: Bool = true) -> (VoiceRecorder, () -> [VoiceRecorder.Failure]) {
        let r = VoiceRecorder(page: fake.page, askPermission: { allowed })
        var failures: [VoiceRecorder.Failure] = []
        r.onFailure = { failures.append($0) }
        return (r, { failures })
    }

    @Test func recordsPausesGoesOnAndSends() async {
        let (r, failures) = recorder()
        await r.start(in: "Alex", key: "1@c.us")
        #expect(r.phase == .recording && !r.canSend)
        r.report("recording", seconds: 3)
        #expect(r.seconds == 3 && r.canSend)
        await r.pause()
        #expect(r.phase == .paused && r.canSend)
        await r.resume()
        #expect(r.phase == .recording && r.seconds == 3)
        await r.send(replyTo: "m1")
        #expect(r.phase == .idle && r.chat == nil && failures().isEmpty)
        #expect(fake.calls == ["start", "pause", "resume", "send Alex m1"])
    }

    @Test func withoutPermissionThePageIsNeverAsked() async {
        let (r, failures) = recorder(allowed: false)
        await r.start(in: "Alex", key: nil)
        #expect(r.phase == .idle && fake.calls.isEmpty && failures() == [.noPermission])
    }

    @Test func thePageGetsTheMicrophoneOnlyWhileStarting() async {
        let (r, _) = recorder()
        #expect(!r.wantsMicrophone)
        fake.holdStart = true
        let task = Task { await r.start(in: "Alex", key: nil) }
        while !fake.isWaiting { await Task.yield() }
        #expect(r.wantsMicrophone)
        fake.release()
        await task.value
        #expect(r.phase == .recording && !r.wantsMicrophone)
    }

    @Test func aStartCancelledMeanwhileStaysCancelled() async {
        let (r, failures) = recorder()
        fake.holdStart = true
        let task = Task { await r.start(in: "Alex", key: nil) }
        while !fake.isWaiting { await Task.yield() }
        await r.pause() // the popover closed
        #expect(r.phase == .idle && fake.calls == ["start", "cancel"])
        fake.release()
        await task.value
        #expect(r.phase == .idle && failures().isEmpty)
    }

    @Test func aRecordingUnderASecondIsThrownAwayOnPause() async {
        let (r, failures) = recorder()
        await r.start(in: "Alex", key: nil)
        await r.pause()
        #expect(r.phase == .idle && fake.calls == ["start", "cancel"] && failures().isEmpty)
    }

    @Test func aFailedSendKeepsTheRecording() async {
        let (r, failures) = recorder()
        await r.start(in: "Alex", key: nil)
        r.report("recording", seconds: 5)
        fake.answers["send"] = "not-sent"
        await r.send(replyTo: nil)
        #expect(r.phase == .paused && r.seconds == 5 && failures() == [.notSent])
        fake.answers["send"] = "reply: no-message"
        await r.send(replyTo: "m")
        #expect(r.isActive && failures() == [.notSent, .replyNotSent])
        fake.answers["send"] = "ok"
        await r.send(replyTo: nil)
        #expect(!r.isActive)
    }

    @Test func aRecorderThatVanishedIsReported() async {
        let (r, failures) = recorder()
        r.report("recording", seconds: 9) // a late report after the end changes nothing
        #expect(r.phase == .idle && r.seconds == 0)
        await r.start(in: "Alex", key: nil)
        r.report("gone", seconds: 2)
        #expect(r.phase == .idle && failures() == [.stopped])
    }

    @Test func aSendInAChatLeftMeanwhileEndsTheRecording() async {
        let (r, failures) = recorder()
        await r.start(in: "Alex", key: nil)
        r.report("recording", seconds: 5)
        fake.answers["send"] = "wrong-chat"
        #expect(await r.send(replyTo: "m") == false)
        #expect(r.phase == .idle && failures() == [.stopped])
    }

    @Test func aRecordingThatIsGoneOnResumeEnds() async {
        let (r, failures) = recorder()
        await r.start(in: "Alex", key: nil)
        r.report("recording", seconds: 5)
        await r.pause()
        fake.answers["resume"] = "gone"
        await r.resume()
        #expect(r.phase == .idle && failures() == [.stopped])
    }

    @Test func aLostPageIsReported() async {
        let (r, failures) = recorder()
        r.pageLost()
        #expect(failures().isEmpty)
        await r.start(in: "Alex", key: nil)
        r.pageLost()
        #expect(r.phase == .idle && failures() == [.stopped])
    }

    @Test func lockingDuringASendThatFailsDeletesTheRecording() async {
        var box: VoiceRecorder?
        var page = fake.page
        page.send = { _, _ in
            await box?.cancel()
            return "not-sent"
        }
        let r = VoiceRecorder(page: page, askPermission: { true })
        box = r
        await r.start(in: "Alex", key: nil)
        r.report("recording", seconds: 5)
        await r.send(replyTo: nil)
        #expect(r.phase == .idle && fake.calls == ["start", "cancel"])
    }

    @Test func knowsItsChatByKeyWhenTwoShareAName() async {
        let (r, _) = recorder()
        await r.start(in: "Alex", key: "1@c.us")
        #expect(r.isFor(title: "Alex", key: "1@c.us") && r.isFor(title: "Alex", key: nil))
        #expect(!r.isFor(title: "Alex", key: "2@c.us") && !r.isFor(title: "Sam", key: "1@c.us"))
    }

    @Test func captureIsOnlyForWhatsAppsMicrophoneOnRequest() {
        func allows(_ host: String = "web.whatsapp.com", camera: Bool = false, main: Bool = true, wanted: Bool = true) -> Bool {
            WebController.allowsCapture(type: camera ? .cameraAndMicrophone : .microphone, isMainFrame: main,
                                        scheme: "https", host: host, wanted: wanted)
        }
        #expect(allows())
        #expect(!allows(wanted: false) && !allows(camera: true) && !allows(main: false) && !allows("example.com"))
    }

    @Test func nothingPlaysWhileRecording() {
        let player = VoicePlayer()
        player.mayPlay = { false }
        player.toggle("a") { nil }
        #expect(player.phase == .idle)
    }

    @Test func theWaveformFillsOnlyWhileRecordingAndStartsEmpty() async {
        let (recorder, _) = recorder()
        recorder.hear([0.1])
        #expect(recorder.levels.isEmpty)
        await recorder.start(in: "Alex", key: nil)
        recorder.hear(Array(repeating: 0.1, count: VoiceRecorder.maxLevels + 20))
        #expect(recorder.levels.count == VoiceRecorder.maxLevels)
        await recorder.cancel()
        #expect(recorder.levels.isEmpty)
    }

    @Test func levelsStayBetweenSilenceAndFull() {
        #expect(VoiceRecorder.level(0) == 0)
        #expect(VoiceRecorder.level(.nan) == 0)
        #expect(VoiceRecorder.level(0.0001) == 0)
        #expect(VoiceRecorder.level(1) == 1)
        #expect(VoiceRecorder.level(0.02) < VoiceRecorder.level(0.1))
    }
}
