import AppKit
import SwiftUI

/// A voice message inside its bubble: play or pause, a bar to seek in, and the time.
struct VoiceMessageView: View {
    let id: String
    /// The length WhatsApp shows, in seconds; 0 when it couldn't be read.
    let length: TimeInterval
    let player: VoicePlayer
    let load: @MainActor () async -> URL?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    static let barWidth: CGFloat = 120

    private var phase: VoicePlayer.Phase { player.phase(of: id) }

    private var time: String {
        // While it plays: how far; otherwise how long.
        if phase == .playing || phase == .paused { return VoicePlayer.clock(player.position) }
        return length > 0 ? VoicePlayer.clock(length) : ""
    }

    var body: some View {
        HStack(spacing: 8) {
            Button { player.toggle(id, load: load) } label: {
                Group {
                    if phase == .loading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: phase == .playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 28, height: 28)
                .background(Circle().fill(.primary.opacity(0.12)))
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(phase == .playing ? "Pause" : "Play voice message")

            bar

            Text(time)
                .font(.caption.monospacedDigit())
                .foregroundStyle(reduceTransparency ? .primary : .secondary)
                .frame(minWidth: 28, alignment: .leading)
        }
    }

    private var bar: some View {
        let progress = player.progress(of: id, known: length)
        return ZStack(alignment: .leading) {
            // Color, not the .primary style: on glass that one is drawn too faint to tell the two apart.
            Capsule().fill(Color.primary.opacity(0.25))
            Capsule().fill(Color.primary.opacity(0.9))
                .frame(width: max(progress > 0 ? 4 : 0, Self.barWidth * progress))
        }
        .frame(width: Self.barWidth, height: 4)
        .frame(height: 28)
        .overlay(SeekArea { player.seek(id, to: $0, load: load) })
    }
}

/// Reports where the mouse is pressed or dragged, as a share of the width. An AppKit view takes the whole drag,
/// so neither the chat's scrolling nor the bubble's own gestures get in its way.
private struct SeekArea: NSViewRepresentable {
    let onSeek: (Double) -> Void

    func makeNSView(context: Context) -> MouseView { MouseView() }
    func updateNSView(_ view: MouseView, context: Context) { view.onSeek = onSeek }

    final class MouseView: NSView {
        var onSeek: (Double) -> Void = { _ in }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { report(event) }
        override func mouseDragged(with event: NSEvent) { report(event) }

        private func report(_ event: NSEvent) {
            guard bounds.width > 0 else { return }
            onSeek(Double(convert(event.locationInWindow, from: nil).x / bounds.width))
        }
    }
}
