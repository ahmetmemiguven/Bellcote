import AppKit
import AVFoundation
import WebKit
import os

private let recordLog = Logger(subsystem: AppIdentity.bundleID, category: "voice")

// MARK: - Recording a voice message

extension WebController {
    func makeVoiceRecorder() -> VoiceRecorder {
        var page = VoiceRecorderPage(
            start: { [weak self] chat in
                await self?.voiceCall("return window.__wbMedia ? await window.__wbMedia.voiceStart(title) : 'no-bridge';",
                                      ["title": chat]) ?? "no-page"
            },
            pause: { [weak self] in
                await self?.voiceCall("return window.__wbMedia ? await window.__wbMedia.voicePause() : 'no-bridge';") ?? "no-page"
            },
            resume: { [weak self] in
                await self?.voiceCall("return window.__wbMedia ? await window.__wbMedia.voiceResume() : 'no-bridge';") ?? "no-page"
            },
            send: { [weak self] chat, replyTo in
                await self?.voiceCall("return window.__wbMedia ? await window.__wbMedia.voiceSend(title, id) : 'no-bridge';",
                                      ["title": chat, "id": replyTo ?? ""]) ?? "no-page"
            },
            cancel: { [weak self] in _ = await self?.voiceCall(Self.cancelRecordingScript) })
        var permission: @MainActor () async -> Bool = { await Self.askForMicrophone() }
        #if DEBUG
        if let demo {
            page = demo.recorderPage(report: { [weak self] in self?.recorder.report($0, seconds: $1) },
                                     hear: { [weak self] in self?.recorder.hear($0) })
            permission = { true }
        }
        #endif
        let recorder = VoiceRecorder(page: page, askPermission: permission)
        recorder.onFailure = { [weak self] failure in
            NSSound.beep()
            self?.media.upload = .failed(Self.recordingMessage(for: failure))
        }
        return recorder
    }

    nonisolated static let cancelRecordingScript =
        "return window.__wbMedia ? await window.__wbMedia.voiceCancel() : 'no-bridge';"

    /// A recorder left open on the page (WhatsApp keeps an unfinished recording in its chat) takes the compose
    /// box's place, and nothing else could be sent there.
    func closeLeftoverRecorder() async {
        guard !recorder.isActive else { return }
        _ = await evaluate(Self.cancelRecordingScript, [:])
    }

    private func voiceCall(_ script: String, _ arguments: [String: Any] = [:]) async -> String {
        let outcome = await evaluate(script, arguments) as? String ?? "error"
        recordLog.notice("recorder: \(outcome, privacy: .public)")
        return outcome
    }

    func startRecording() {
        guard state.accessPolicy.allowsChatActions, state.chatReady, !media.upload.isSending,
              let chat = state.current else { return }
        voice.pause() // or the microphone would record it
        media.upload = .idle
        let key = state.currentKey
        Task { await recorder.start(in: chat, key: key) }
    }

    func sendRecording() {
        guard state.accessPolicy.allowsChatActions, recorder.canSend else { return }
        let reply = state.currentReply
        Task {
            if await recorder.send(replyTo: reply?.messageID), state.replyTarget == reply { state.setReply(nil) }
        }
    }

    /// Before another chat opens: WhatsApp would keep the unfinished recording in the old chat, where Bellcote
    /// no longer shows it. Returns whether the page has one to cancel.
    func dropRecording(unlessFor title: String, key: String?) -> Bool {
        guard recorder.isActive, recorder.phase != .sending, !recorder.isFor(title: title, key: key) else { return false }
        recorder.forget()
        return true
    }

    /// macOS asks once; the popover stays open under its window.
    static func askForMicrophone() async -> Bool {
        switch await MicrophoneAccess.read() {
        case .allowed: return true
        case .notAsked:
            GlassPopover.providerHolds += 1
            defer { GlassPopover.providerHolds = max(0, GlassPopover.providerHolds - 1) }
            return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    nonisolated static func recordingMessage(for failure: VoiceRecorder.Failure) -> String {
        switch failure {
        case .noPermission:
            return String(localized: "Bellcote may not use the microphone · allow it in System Settings → Privacy & Security → Microphone")
        case .notStarted: return String(localized: "Couldn't start recording")
        case .stopped: return String(localized: "The recording stopped and wasn't sent")
        case .notSent: return String(localized: "Couldn't send the voice message")
        case .replyNotSent:
            return String(localized: "Couldn't send this reply · cancel the reply to send it as a normal message")
        }
    }

    /// WhatsApp's page gets the microphone only for a recording the user just started here; never the camera.
    nonisolated static func allowsCapture(type: WKMediaCaptureType, isMainFrame: Bool, scheme: String, host: String,
                                          wanted: Bool) -> Bool {
        wanted && type == .microphone && isTrustedBridgeSender(isMainFrame: isMainFrame, scheme: scheme, host: host)
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        let ok = Self.allowsCapture(type: type, isMainFrame: frame.isMainFrame, scheme: origin.protocol,
                                    host: origin.host, wanted: recorder.wantsMicrophone)
        recordLog.notice("microphone for the page: \(ok, privacy: .public)")
        decisionHandler(ok ? .grant : .deny)
    }
}
