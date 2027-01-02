import SwiftUI

// MARK: - Loading status

struct LoadingStatus: View {
    let loading: LoadingProgress
    var showsPercent = true
    var onRetry: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let labelFont = Font.title3.weight(.semibold)

    var body: some View {
        // Tick every second so a stall is noticed even when no new event arrives.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let stalled = loading.isStalled(at: context.date)
            Group {
                if stalled {
                    stalledRow
                        .transition(.opacity)
                } else {
                    progressRow
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: stalled)
            .accessibilityElement(children: stalled ? .contain : .combine)
            .accessibilityLabel(stalled ? Text(loading.stalledLabel)
                                        : Text(loading.accessibilityLabel(stalled: false)))
        }
        .frame(maxWidth: .infinity)
    }

    private var progressRow: some View {
        HStack(spacing: 9) {
            if !reduceMotion {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
            }
            Text(loading.label)
                .font(Self.labelFont)
                .foregroundStyle(.primary.opacity(0.75))
                .breathing(!reduceMotion)
                .contentTransition(.opacity)
            if showsPercent, let percent = loading.percent, let text = loading.percentText {
                Text(text)
                    .font(Self.labelFont.monospacedDigit())
                    .foregroundStyle(.primary)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(percent)))
                    .animation(.smooth(duration: 0.3), value: percent)
            }
        }
        .lineLimit(1)
    }

    private var stalledRow: some View {
        HStack(spacing: 8) {
            Image(systemName: loading.stage == .failed ? "wifi.slash" : "wifi.exclamationmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(loading.stalledLabel)
                .font(Self.labelFont)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Button(action: onRetry) {
                Text("Try again")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .contentShape(Capsule())
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .glassEffectTransition(Motion.glassTransition(reduceMotion: reduceMotion))
                    .contrastBorder(Capsule())
            }
            .buttonStyle(.plain)
            .help("Reload WhatsApp Web (⌘R)")
            .accessibilityHint("Reloads WhatsApp Web")
        }
    }
}

private extension View {
    @ViewBuilder
    func breathing(_ active: Bool) -> some View {
        if active { modifier(Breathe()) } else { self }
    }
}

private struct Breathe: ViewModifier {
    private static let period: TimeInterval = 2.4

    func body(content: Content) -> some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let wave = (sin(t / Self.period * 2 * .pi) + 1) / 2
            content.opacity(0.55 + 0.45 * wave)
        }
    }
}
