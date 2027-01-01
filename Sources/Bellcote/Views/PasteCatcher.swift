import AppKit
import SwiftUI

/// Sees ⌘V before the Edit menu hands it to the text field, which can only paste text.
/// `onPaste` returns false to let the normal text paste go ahead; its flag is true while the key is held down.
struct PasteCatcher: NSViewRepresentable {
    let onPaste: (_ pasteboard: NSPasteboard, _ isRepeat: Bool) -> Bool

    func makeNSView(context: Context) -> CatcherView { CatcherView() }
    func updateNSView(_ view: CatcherView, context: Context) { view.onPaste = onPaste }

    final class CatcherView: NSView {
        var onPaste: ((NSPasteboard, Bool) -> Bool)?

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard Self.isPaste(event) else { return super.performKeyEquivalent(with: event) }
            // An input method (e.g. Japanese) is composing: leave the key to it.
            if let editor = window?.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
            return onPaste?(.general, event.isARepeat) ?? false
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        /// `characters`, as the menu matches it: on a Russian or Greek layout only ⌘ turns the key into "v".
        static func isPaste(_ event: NSEvent) -> Bool {
            event.type == .keyDown
                && event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command
                && event.characters?.lowercased() == "v"
        }
    }
}
