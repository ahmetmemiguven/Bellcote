import SwiftUI

// MARK: - Loading status

struct LoadingStatus: View {
    let loading: LoadingProgress
    let character: AnimationCharacter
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
                .loadingAnimation(LoadingAnimation.style(character, reduceMotion: reduceMotion))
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
                    .contrastBorder(Capsule())
            }
            .buttonStyle(.plain)
            .help("Reload WhatsApp Web (⌘R)")
            .accessibilityHint("Reloads WhatsApp Web")
        }
    }
}

enum LoadingAnimation: Equatable {
    case shimmer
    case breathe
    case none

    static func style(_ character: AnimationCharacter, reduceMotion: Bool) -> LoadingAnimation {
        if reduceMotion { return .none }
        switch character {
        case .a: return .shimmer
        case .b: return .breathe
        }
    }
}

extension View {
    @ViewBuilder
    func loadingAnimation(_ style: LoadingAnimation) -> some View {
        switch style {
        case .shimmer: modifier(Shimmer())
        case .breathe: modifier(Breathe())
        case .none: self
        }
    }
}

private struct Shimmer: ViewModifier {
    private static let period: TimeInterval = 1.8

    func body(content: Content) -> some View {
        content.overlay {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let phase = (t.truncatingRemainder(dividingBy: Self.period)) / Self.period
                GeometryReader { geo in
                    let band = max(geo.size.width * 0.35, 30)
                    LinearGradient(colors: [.clear, .primary.opacity(0.9), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: band)
                        .offset(x: -band + (geo.size.width + 2 * band) * phase)
                }
            }
            .mask(content)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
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
