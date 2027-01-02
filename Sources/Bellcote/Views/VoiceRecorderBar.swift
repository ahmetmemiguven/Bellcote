import SwiftUI

/// Takes the compose box's place while a voice message is recorded: delete, the time, pause or go on, send.
struct VoiceRecorderBar: View {
    let recorder: VoiceRecorder
    let onSend: () -> Void
    /// The composer's mic/send glass: the time pill takes its ID, so the button grows into the bar and back.
    var glassID: String?
    var glassNamespace: Namespace.ID?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var paused: Bool { recorder.phase == .paused }
    /// Red while the microphone is open, neutral when paused or sending.
    private var listening: Bool { recorder.phase == .recording }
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
                if recorder.phase == .recording && !recorder.levels.isEmpty {
                    RecordingWave(levels: recorder.levels)
                        .frame(height: 20)
                        .accessibilityElement()
                        .accessibilityLabel(status)
                } else {
                    Text(status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            // The text field's shape, whose place it takes.
            .glassCard(listening ? .regular.tint(.red.opacity(0.3)) : .regular, in: RoundedRectangle(cornerRadius: 18))
            .modifier(SharedGlassID(id: glassID, namespace: glassNamespace))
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

/// The last seconds of the recording as bars, newest at the right. Older bars fade out at the left.
struct RecordingWave: View {
    let levels: [Double]

    private static let width: CGFloat = 2.5
    private static let step: CGFloat = 5

    var body: some View {
        Canvas { context, size in
            for (index, level) in levels.reversed().enumerated() {
                let x = size.width - Self.width - CGFloat(index) * Self.step
                guard x >= 0 else { break }
                let height = max(Self.width, size.height * level)
                let bar = CGRect(x: x, y: (size.height - height) / 2, width: Self.width, height: height)
                context.opacity = min(1, 0.25 + x / max(size.width * 0.4, 1))
                context.fill(Path(roundedRect: bar, cornerRadius: Self.width / 2), with: .foreground)
            }
        }
    }
}

/// `glassEffectID` for a view that may have no namespace to share.
struct SharedGlassID: ViewModifier {
    let id: String?
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let namespace { content.glassEffectID(id, in: namespace) } else { content }
    }
}
