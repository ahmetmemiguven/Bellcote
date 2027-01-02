import Foundation
import JavaScriptCore
import Testing
@testable import Bellcote

/// The recording part of `BridgeMedia.script` against a fake of WhatsApp's recorder: the mic button opens it
/// and asks for the microphone, pausing stops the track, Send and Cancel close it.
struct VoiceRecordingBridgeTests {
    private func page() throws -> JSContext {
        let ctx = try #require(JSContext())
        ctx.evaluateScript("""
            var window = globalThis, posted = [], sent = 0, deleted = 0, starts = 0, open = false, stuck = false;
            window.webkit = { messageHandlers: { bellcote: { postMessage: function (m) { posted.push(m); } } } };
            var chat = 'Alex';
            window.__bellcote = { matches: function (t) { return t === chat; } };
            var clock = 0;
            Date.now = function () { return clock; };
            var setTimeout = function (f, ms) { clock += ms || 0; f(); };
            var beat = null;
            var setInterval = function (f) { beat = f; return 1; };
            var clearInterval = function () { beat = null; };
            function MouseEvent(type) { this.type = type; }
            var track = null, denied = false, tracks = [], slow = false, late = [];
            function listen() {
              navigator.mediaDevices.getUserMedia({ audio: true }).then(function (s) { open = true; }, function () { open = false; });
            }
            var navigator = { mediaDevices: { getUserMedia: function () {
              if (denied) return Promise.reject(new Error('denied'));
              var t = { readyState: 'live', stop: function () { this.readyState = 'ended'; } };
              track = t;
              tracks.push(t);
              if (slow) return new Promise(function (ok) { late.push(function () { ok({ getTracks: function () { return [t]; } }); }); });
              return Promise.resolve({ getTracks: function () { return [t]; } });
            } } };
            function part(on) {
              return { closest: function () { return null; }, textContent: '',
                       getBoundingClientRect: function () { return { width: 20, height: 20 }; },
                       dispatchEvent: function (e) { on(e.type); return true; } };
            }
            var ready = part(function (t) { if (t === 'mousedown' || t === 'click') { starts++; listen(); } });
            var send = part(function (t) { if (t === 'click' && !stuck) { sent++; open = false; track.stop(); } });
            var cancel = part(function (t) { if (t === 'click') { deleted++; open = false; track.stop(); } });
            var toggle = part(function (t) {
              if (t !== 'click') return;
              if (track.readyState === 'live') track.stop(); else listen();
            });
            var timer = part(function () {}); timer.textContent = '1:05';
            var document = {
              querySelector: function () { return null; },
              querySelectorAll: function (sel) {
                if (sel.indexOf('timer') >= 0) return open ? [timer] : [];
                if (sel !== '#main footer svg title') return [];
                var icon = function (name, button) { return { textContent: name, closest: function () { return button; } }; };
                if (!open) return [icon('ic-mic', ready)];
                return [icon('ic-delete', cancel), icon('ic-send-filled', send),
                        icon(track.readyState === 'live' ? 'ic-pause-filled' : 'ic-keyboard-voice-filled', toggle)];
              } };
            var out = 'waiting';
            function run(name, a, b) {
              out = 'waiting';
              window.__wbMedia[name](a, b).then(function (v) { out = v; }, function (e) { out = 'error ' + e; });
            }
            """)
        ctx.evaluateScript(BridgeMedia.script)
        #expect(ctx.exception == nil, "\(String(describing: ctx.exception))")
        return ctx
    }

    private func run(_ ctx: JSContext, _ call: String) -> String {
        ctx.evaluateScript("run(\(call))")
        #expect(ctx.exception == nil, "\(String(describing: ctx.exception))")
        return ctx.evaluateScript("out")?.toString() ?? ""
    }

    private func value(_ ctx: JSContext, _ expression: String) -> String {
        ctx.evaluateScript(expression)?.toString() ?? ""
    }

    @Test func recordsPausesResumesAndSends() throws {
        let ctx = try page()
        #expect(run(ctx, "'voiceStart', 'Alex'") == "ok")
        #expect(value(ctx, "starts") == "1") // not started twice by one press
        ctx.evaluateScript("beat()")
        #expect(value(ctx, "posted[0].type + ' ' + posted[0].state + ' ' + posted[0].seconds") == "voiceRecording recording 65")
        #expect(run(ctx, "'voicePause'") == "ok")
        #expect(value(ctx, "track.readyState") == "ended")
        ctx.evaluateScript("beat()")
        #expect(value(ctx, "posted[1].state") == "paused")
        #expect(run(ctx, "'voiceResume'") == "ok")
        #expect(value(ctx, "track.readyState") == "live")
        #expect(run(ctx, "'voiceSend', 'Alex', ''") == "ok")
        #expect(value(ctx, "sent + ' ' + deleted + ' ' + track.readyState + ' ' + (beat === null)") == "1 0 ended true")
    }

    @Test func cancelDeletesAndStopsTheMicrophone() throws {
        let ctx = try page()
        #expect(run(ctx, "'voiceStart', 'Alex'") == "ok")
        #expect(run(ctx, "'voiceCancel'") == "ok")
        #expect(value(ctx, "sent + ' ' + deleted + ' ' + track.readyState") == "0 1 ended")
        #expect(run(ctx, "'voiceCancel'") == "ok") // nothing open: nothing pressed
        #expect(value(ctx, "deleted") == "1")
    }

    @Test func neverStartsOrSendsInAnotherChat() throws {
        let ctx = try page()
        #expect(run(ctx, "'voiceStart', 'Sam'") == "wrong-chat")
        #expect(value(ctx, "starts") == "0")
        #expect(run(ctx, "'voiceStart', 'Alex'") == "ok")
        ctx.evaluateScript("chat = 'Sam'")
        #expect(run(ctx, "'voiceSend', 'Alex', ''") == "wrong-chat")
        #expect(value(ctx, "sent") == "0")
    }

    @Test func aRefusedMicrophoneIsNotARecording() throws {
        let ctx = try page()
        ctx.evaluateScript("denied = true")
        #expect(run(ctx, "'voiceStart', 'Alex'").hasPrefix("not-started"))
        #expect(value(ctx, "posted.length") == "0")
    }

    @Test func aSendThatDoesNotFinishIsReportedAndWatchedOn() throws {
        let ctx = try page()
        #expect(run(ctx, "'voiceStart', 'Alex'") == "ok")
        ctx.evaluateScript("stuck = true")
        #expect(run(ctx, "'voiceSend', 'Alex', ''") == "not-sent")
        #expect(value(ctx, "beat !== null") == "true")
        // WhatsApp closes the recorder by itself: two looks, then it is gone and nothing listens.
        ctx.evaluateScript("open = false; beat(); beat();")
        #expect(value(ctx, "posted[posted.length - 1].state + ' ' + track.readyState + ' ' + (beat === null)") == "gone ended true")
    }

    /// Delivers the microphone after `ms` of the page's waiting.
    private func deliver(_ ctx: JSContext, after ms: Int, meanwhile: String = "") {
        ctx.evaluateScript("""
            slow = true;
            var due = clock + \(ms), before = false;
            setTimeout = function (f, t) {
              clock += t || 0;
              if (!before && late.length) { before = true; \(meanwhile) }
              if (clock >= due) late.splice(0).forEach(function (g) { g(); });
              f();
            };
            """)
    }

    private var anyLive: String { "tracks.some(function (t) { return t.readyState === 'live'; })" }

    @Test func aSlowMicrophoneIsOpenedOnce() throws {
        let ctx = try page()
        deliver(ctx, after: 4000)
        #expect(run(ctx, "'voiceStart', 'Alex'") == "ok")
        #expect(value(ctx, "starts + ' ' + tracks.length") == "1 1")
    }

    @Test func aMicrophoneThatOpensAfterCancelIsStopped() throws {
        let ctx = try page()
        deliver(ctx, after: 2000, meanwhile: "window.__wbMedia.voiceCancel();")
        #expect(run(ctx, "'voiceStart', 'Alex'") == "cancelled")
        #expect(value(ctx, anyLive) == "false")
        #expect(value(ctx, "open + ' ' + deleted") == "false 1")
    }

    @Test func aMicrophoneThatOpensAfterTheTimeoutIsStopped() throws {
        let ctx = try page()
        deliver(ctx, after: 12000)
        #expect(run(ctx, "'voiceStart', 'Alex'").hasPrefix("not-started"))
        #expect(value(ctx, anyLive + " + ' ' + open") == "false false")
    }

    @Test func aPauseDuringAResumeStillPauses() throws {
        let ctx = try page()
        #expect(run(ctx, "'voiceStart', 'Alex'") == "ok")
        #expect(run(ctx, "'voicePause'") == "ok")
        deliver(ctx, after: 1000, meanwhile: "window.__wbMedia.voicePause().then(function (v) { paused = v; });")
        ctx.evaluateScript("var paused = '';")
        #expect(run(ctx, "'voiceResume'") == "ok")
        #expect(value(ctx, "paused") == "ok")
        #expect(value(ctx, anyLive) == "false")
    }

    @Test func aReplyThatCannotBeSetLeavesTheRecordingPaused() throws {
        let ctx = try page()
        ctx.evaluateScript("var CSS = { escape: function (s) { return s; } };")
        #expect(run(ctx, "'voiceStart', 'Alex'") == "ok")
        #expect(run(ctx, "'voiceSend', 'Alex', 'gone'") == "reply: no-message")
        #expect(value(ctx, "sent + ' ' + open + ' ' + " + anyLive) == "0 true false")
    }

    @Test func anUnfinishedSendLeavesTheRecordingPaused() throws {
        let ctx = try page()
        #expect(run(ctx, "'voiceStart', 'Alex'") == "ok")
        ctx.evaluateScript("stuck = true")
        #expect(run(ctx, "'voiceSend', 'Alex', ''") == "not-sent")
        #expect(value(ctx, "open + ' ' + " + anyLive) == "true false")
    }

    /// The waveform: loudness is read from WhatsApp's own stream while it records, and closes with it.
    @Test func reportsHowLoudTheMicrophoneIs() throws {
        let ctx = try page()
        ctx.evaluateScript("""
            var closed = 0;
            function AudioContext() { this.state = 'running'; }
            AudioContext.prototype = {
              createMediaStreamSource: function () { return { connect: function () {}, disconnect: function () {} }; },
              createAnalyser: function () {
                return { getFloatTimeDomainData: function (s) { s.fill(0.5, 0, s.length / 2); s.fill(0.1, s.length / 2); } };
              },
              close: function () { closed++; },
            };
            """)
        #expect(run(ctx, "'voiceStart', 'Alex'") == "ok")
        ctx.evaluateScript("posted = []; beat();")
        let levels = ctx.evaluateScript("(posted.find((m) => m.type === 'voiceLevels') || {}).levels")?.toArray() as? [Double] ?? []
        #expect(levels.count == 2)
        #expect(abs((levels.first ?? 0) - 0.5) < 0.001)
        #expect(abs((levels.last ?? 0) - 0.1) < 0.001)
        #expect(run(ctx, "'voicePause'") == "ok")
        #expect(ctx.evaluateScript("closed").toInt32() == 1)
        ctx.evaluateScript("posted = []; beat();")
        #expect(ctx.evaluateScript("posted.some((m) => m.type === 'voiceLevels')").toBool() == false)
    }

    @Test func aFailingMeterClosesAndLeavesTheRecordingAlone() throws {
        let ctx = try page()
        ctx.evaluateScript("""
            var closed = 0;
            function AudioContext() {}
            AudioContext.prototype = { createMediaStreamSource: function () { throw new Error('no'); }, close: function () { closed++; } };
            """)
        #expect(run(ctx, "'voiceStart', 'Alex'") == "ok")
        #expect(value(ctx, "closed") == "1")
        ctx.evaluateScript("posted = []; beat();")
        #expect(value(ctx, "posted.map((m) => m.type).join()") == "voiceRecording")
    }
}
