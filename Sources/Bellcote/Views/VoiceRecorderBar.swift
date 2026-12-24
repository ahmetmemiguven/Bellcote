import SwiftUI

/// Takes the compose box's place while a voice message is recorded: delete, the time, pause or go on, send.
struct VoiceRecorderBar: View {
    let recorder: VoiceRecorder
    let onSend: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var paused: Bool { recorder.phase == .paused }
    private var busy: Bool { recorder.phase == .starting || recorder.phase == .sending }

    var body: some View {
        HStack(spacing: 8) {
            Button { Task { await recorder.cancel() } } label: { icon("trash") }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(recorder.phase == .sending)
                .help("Delete recording")
                .accessibilityLabel("Delete recording")

            HStack(spacing: 8) {
                Image(systemName: paused ? "pause.fill" : "circle.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(paused ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                    .symbolEffect(.pulse, isActive: recorder.phase == .recording && !reduceMotion)
                Text(VoicePlayer.clock(TimeInterval(recorder.seconds)))
                    .font(.body.monospacedDigit())
                Text(status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18))
            .contrastBorder(RoundedRectangle(cornerRadius: 18))
            .accessibilityElement(children: .combine)

            Button { Task { paused ? await recorder.resume() : await recorder.pause() } } label: {
                icon(paused ? "mic.fill" : "pause.fill")
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .disabled(busy || recorder.seconds < VoiceRecorder.minSeconds)
            .help(paused ? "Resume recording" : "Pause recording")
            .accessibilityLabel(paused ? "Resume recording" : "Pause recording")

            Button(action: onSend) { icon(recorder.phase == .sending ? "ellipsis" : "arrow.up") }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .tint(.green)
                .disabled(!recorder.canSend)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Send voice message (⌘↩)")
                .accessibilityLabel(recorder.phase == .sending ? "Sending" : "Send voice message")
        }
    }

    private var status: String {
        switch recorder.phase {
        case .paused: String(localized: "Paused", comment: "Accessibility value of a voice message.")
        case .sending: String(localized: "Sending")
        default: String(localized: "Recording", comment: "A voice message is being recorded.")
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .semibold))
            .frame(width: 22, height: 22)
    }
}
