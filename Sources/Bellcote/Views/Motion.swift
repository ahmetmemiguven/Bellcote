import SwiftUI

// MARK: - Motion

enum Motion {
    /// `Animation` isn't Equatable, so tests compare this instead.
    enum Style: Equatable {
        case smooth
        case crossfade
    }

    static func style(reduceMotion: Bool) -> Style { reduceMotion ? .crossfade : .smooth }

    static func morph(reduceMotion: Bool) -> Animation {
        switch style(reduceMotion: reduceMotion) {
        case .smooth: return .smooth(duration: 0.3)
        case .crossfade: return .easeInOut(duration: 0.2)
        }
    }

    static func transition(reduceMotion: Bool) -> AnyTransition {
        switch style(reduceMotion: reduceMotion) {
        case .smooth: return AnyTransition(.blurReplace).combined(with: .opacity)
        case .crossfade: return .opacity
        }
    }

    /// A chat travelling through the strip to the front and growing into the header. Longer than `morph`, because
    /// it crosses most of the popover. No bounce: it made the row wobble.
    static func strip(reduceMotion: Bool) -> Animation {
        switch style(reduceMotion: reduceMotion) {
        case .smooth: return .smooth(duration: 0.4)
        case .crossfade: return .easeInOut(duration: 0.2)
        }
    }

    /// When the strip has settled, counted from the switch (its animation starts a few frames later).
    static let stripSettle: TimeInterval = 0.42

    /// The name in the strip's open chat: it waits until the avatar has nearly arrived, or the two cross on the way.
    static func nameReveal(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.22)),
                           removal: .opacity.animation(.easeOut(duration: 0.1)))
    }

    /// `GlassEffectTransition` isn't Equatable, so tests compare this instead.
    enum GlassKind: Equatable {
        case materialize
        case identity
    }

    static func glassKind(reduceMotion: Bool) -> GlassKind {
        switch style(reduceMotion: reduceMotion) {
        case .smooth: return .materialize
        case .crossfade: return .identity
        }
    }

    static func glassTransition(reduceMotion: Bool) -> GlassEffectTransition {
        switch glassKind(reduceMotion: reduceMotion) {
        case .materialize: return .materialize
        case .identity: return .identity
        }
    }

    /// Duration and curve of a window frame animation (the viewer panel growing from or shrinking into a thumbnail).
    static func windowTiming(_ style: Style, opening: Bool) -> (duration: TimeInterval, controlPoints: [Float]) {
        switch (style, opening) {
        case (.smooth, false): return (0.26, [0.4, 0, 0.9, 0.6])
        case (.smooth, true): return (0.32, [0.2, 0.8, 0.2, 1])
        case (.crossfade, _): return (0.2, [0.42, 0, 0.58, 1])
        }
    }

    @MainActor static func configure(_ context: NSAnimationContext, _ style: Style, opening: Bool) {
        let timing = windowTiming(style, opening: opening)
        let p = timing.controlPoints
        context.duration = timing.duration
        context.timingFunction = CAMediaTimingFunction(controlPoints: p[0], p[1], p[2], p[3])
    }
}
