import CoreGraphics
import Foundation

enum PopoverHeight {
    static let width: CGFloat = 420, min: CGFloat = 360, max: CGFloat = 720, threshold: CGFloat = 8

    struct Input: Equatable {
        var loggedIn: Bool
        var chatsLoaded: Bool
        var searchActive: Bool
        var chatReady: Bool
        var chromeHeight: CGFloat
        var contentHeight: CGFloat?
    }

    static func next(current: CGFloat, input: Input) -> CGFloat? {
        guard input.loggedIn, input.chatsLoaded else {
            return abs(max - current) >= threshold ? max : nil
        }
        guard input.searchActive || input.chatReady else { return nil }
        guard let content = input.contentHeight else { return nil }
        let target = Swift.min(Swift.max(input.chromeHeight + content, min), max)
        return abs(target - current) >= threshold ? target : nil
    }
}
