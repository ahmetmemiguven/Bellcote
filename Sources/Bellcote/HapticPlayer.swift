import AppKit

@MainActor enum HapticPlayer {
    static func play(_ pattern: HapticPattern, strength: HapticStrength) {
        let feedback: NSHapticFeedbackManager.FeedbackPattern = switch strength {
        case .light: .alignment
        case .normal: .generic
        case .strong: .levelChange
        }
        for offset in HapticSchedule.offsets(for: pattern) {
            DispatchQueue.main.asyncAfter(deadline: .now() + offset) {
                NSHapticFeedbackManager.defaultPerformer.perform(feedback, performanceTime: .now)
            }
        }
    }
}
