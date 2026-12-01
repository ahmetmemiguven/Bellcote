import Foundation

enum KeyboardNav {
    static let maxDigit = 9

    static func chat(forDigit digit: Int, in strip: [ChatSummary]) -> ChatSummary? {
        guard (1...maxDigit).contains(digit), strip.indices.contains(digit - 1) else { return nil }
        return strip[digit - 1]
    }

    static func shortcutLabel(forIndex index: Int) -> String? {
        guard index >= 0, index < maxDigit else { return nil }
        return "⌘\(index + 1)"
    }

    enum EscapeAction: Equatable {
        case exitSearch
        case cancelReply
        case closePopover
        case closeViewer
        case cancelSend
        case cancelLink
    }

    /// The popover's key monitor takes every Esc, so the confirmation cards' own Cancel shortcuts never
    /// see it; the cards are cancelled here.
    static func escapeAction(searchActive: Bool, replyActive: Bool = false,
                             viewerOpen: Bool = false, sendPending: Bool = false,
                             linkPending: Bool = false) -> EscapeAction {
        if viewerOpen { return .closeViewer }
        if searchActive { return .exitSearch }
        if linkPending { return .cancelLink }
        if sendPending { return .cancelSend }
        return replyActive ? .cancelReply : .closePopover
    }
}
