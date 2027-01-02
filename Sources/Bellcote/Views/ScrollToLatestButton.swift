import SwiftUI

// MARK: - Scroll to latest

/// A glass circle at the bottom right of the message list once the user has scrolled about a screen up. The badge
/// counts the messages that arrived meanwhile. The glass container stays while the button comes and goes, so its
/// glass can materialize; the badge is outside it, or the glass would cover it.
struct ScrollToLatestButton: View {
    let shown: Bool
    let newCount: Int
    let action: () -> Void

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        GlassEffectContainer {
            button
        }
        .overlay(alignment: .topTrailing) {
            if shown && newCount > 0 { badge }
        }
        .animation(Motion.morph(reduceMotion: reduceMotion), value: shown)
        .animation(Motion.morph(reduceMotion: reduceMotion), value: newCount)
    }

    private var button: some View {
        ZStack {
            if shown {
                Button(action: action) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(reduceTransparency ? .identity : .regular.interactive(), in: Circle())
                .background { if reduceTransparency { Circle().fill(Color(nsColor: .windowBackgroundColor)) } }
                .contrastBorder(Circle())
                .help("Scroll to latest")
                .accessibilityLabel("Scroll to latest")
                .accessibilityValue(newCount > 0 ? String(localized: "\(newCount) new messages") : "")
                .glassEffectTransition(Motion.glassTransition(reduceMotion: reduceMotion))
                .transition(.opacity)
            }
        }
    }

    private var badge: some View {
        Text(verbatim: newCount > 99 ? "99+" : "\(newCount)")
            .font(.system(size: 10, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 16, minHeight: 16)
            .background(Capsule().fill(Contrast.badgeFill(contrast)))
            .contrastBorder(Capsule())
            .offset(x: 5, y: -5)
            .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Sticky date

/// The day of the topmost visible message, pinned at the top of the list while it scrolls.
struct StickyDatePill: View {
    let label: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if let label {
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(reduceTransparency ? .primary : .secondary)
                    .contentTransition(.opacity)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .glassEffect(reduceTransparency ? .identity : .regular, in: Capsule())
                    .background { if reduceTransparency { Capsule().fill(Color(nsColor: .windowBackgroundColor)) } }
                    .contrastBorder(Capsule())
                    .glassEffectTransition(Motion.glassTransition(reduceMotion: reduceMotion))
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true) // the separators in the list are the headers
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.3), value: label == nil)
        .animation(.easeInOut(duration: 0.15), value: label)
    }
}
