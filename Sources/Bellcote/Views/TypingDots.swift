import AppKit
import SwiftUI

// MARK: - Typing indicator

/// On a chat bubble's avatar while someone types there.
struct TypingBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TypingDots(style: Motion.style(reduceMotion: reduceMotion))
            .frame(width: 24, height: 15)
            .background(Capsule().fill(.regularMaterial))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5))
            .contrastBorder(Capsule())
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// At the end of the open chat's messages while the other person types. Its glass carries `TypingBubble.glassID`;
/// the message that arrives takes that ID over, so the capsule grows into the new bubble (see NativeChatView).
struct TypingBubble: View {
    static let glassID = "typing"
    let status: TypingStatus
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack {
            TypingDots(style: Motion.style(reduceMotion: reduceMotion))
                .frame(width: 26, height: 14)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .bubbleSurface(.incoming, in: RoundedRectangle(cornerRadius: 16))
                .glassEffectID(Self.glassID, in: namespace)
                .glassEffectTransition(Motion.glassTransition(reduceMotion: reduceMotion))
                .contrastBorder(RoundedRectangle(cornerRadius: 16))
                .accessibilityElement()
                .accessibilityLabel(status.label)
            Spacer(minLength: 48)
        }
        .transition(.opacity)
    }
}

/// Three dots animated by Core Animation, outside the app's process. A repeating SwiftUI symbol effect here
/// took about a third of a CPU core (debug build).
private struct TypingDots: NSViewRepresentable {
    let style: Motion.Style

    func makeNSView(context: Context) -> TypingDotsView { TypingDotsView() }
    func updateNSView(_ view: TypingDotsView, context: Context) { view.style = style }
}

private final class TypingDotsView: NSView {
    private static let size: CGFloat = 3.5
    private static let gap: CGFloat = 2.5
    private let dots = (0..<3).map { _ in CALayer() }

    var style: Motion.Style = .crossfade {
        didSet { if style != oldValue { animate() } }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for dot in dots {
            dot.bounds = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
            dot.cornerRadius = Self.size / 2
            layer?.addSublayer(dot)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, dot) in dots.enumerated() {
            dot.position = CGPoint(x: bounds.midX + CGFloat(i - 1) * (Self.size + Self.gap), y: bounds.midY)
        }
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        recolor()
    }

    // Layers lose their animations when the view leaves its window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        recolor()
        animate()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func recolor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for dot in dots { dot.backgroundColor = NSColor.labelColor.cgColor }
        }
    }

    /// Fades the dots in turn; Reduce Motion leaves them still.
    private func animate() {
        for dot in dots { dot.removeAllAnimations() }
        guard window != nil, style != .crossfade else { return }
        let start = CACurrentMediaTime()
        for (i, dot) in dots.enumerated() {
            let animation = CAKeyframeAnimation(keyPath: "opacity")
            animation.values = [0.4, 1, 0.4, 0.4]
            animation.keyTimes = [0, 0.2, 0.4, 1]
            animation.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3)
            animation.duration = 1.2
            animation.beginTime = start + Double(i) * 0.16
            animation.fillMode = .backwards
            animation.repeatCount = .infinity
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            dot.add(animation, forKey: "typing")
        }
    }
}
