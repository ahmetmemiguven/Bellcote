import CoreGraphics

/// Tags each measurement with the chat it was taken in, so the previous chat's or the spinner's
/// height is never applied to a newly opened chat.
struct ContentHeightTracker: Equatable {
    private(set) var height: CGFloat?
    private(set) var chat: String?

    /// Heights of 0 or less are ignored: on the way back from search an empty total arrives
    /// before the chat views are measured again.
    mutating func measured(_ height: CGFloat, chat: String?, accepted: Bool) {
        guard accepted, height > 0 else { return }
        self.height = height
        self.chat = chat
    }

    func contentHeight(for current: String?) -> CGFloat? {
        guard let height, chat == current else { return nil }
        return height
    }
}
