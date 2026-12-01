import SwiftUI

// MARK: - Motion

enum Motion {
    /// `Animation` isn't Equatable, so tests compare this instead.
    enum Style: Equatable {
        case spring
        case smooth
        case crossfade
    }

    static func style(_ character: AnimationCharacter, reduceMotion: Bool) -> Style {
        if reduceMotion { return .crossfade }
        switch character {
        case .a: return .spring
        case .b: return .smooth
        }
    }

    static func morph(_ character: AnimationCharacter, reduceMotion: Bool) -> Animation {
        switch style(character, reduceMotion: reduceMotion) {
        case .spring: return .spring(response: 0.35, dampingFraction: 0.7)
        case .smooth: return .smooth(duration: 0.3)
        case .crossfade: return .easeInOut(duration: 0.2)
        }
    }

    static func transition(_ character: AnimationCharacter, reduceMotion: Bool) -> AnyTransition {
        switch style(character, reduceMotion: reduceMotion) {
        case .spring: return .scale(scale: 0.92).combined(with: .opacity)
        case .smooth: return AnyTransition(.blurReplace).combined(with: .opacity)
        case .crossfade: return .opacity
        }
    }
}
