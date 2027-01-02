import AppKit
import SwiftUI

/// A message's right-click menu, on its whole area. Plain `.contextMenu` isn't enough: selectable text opens
/// macOS's own text menu instead, and padding and glass take no clicks at all.
struct MessageMenu<Items: View>: ViewModifier {
    @ViewBuilder let items: () -> Items
    @State var hovering = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .contextMenu { items() } // for VoiceOver, and until the pointer is noticed
            .overlay {
                // Only under the pointer: one more view in every row would slow scrolling.
                if hovering { RightClickCatcher(items: items) }
            }
            .hoverDwell($hovering, waitsForScroll: false)
    }
}

extension View {
    func messageMenu<Items: View>(@ViewBuilder _ items: @escaping () -> Items) -> some View {
        modifier(MessageMenu(items: items))
    }
}

/// Takes right clicks (and Control-clicks) only; everything else goes to the views below.
private struct RightClickCatcher<Items: View>: NSViewRepresentable {
    let items: () -> Items

    func makeNSView(context: Context) -> CatcherView { CatcherView() }

    func updateNSView(_ view: CatcherView, context: Context) {
        view.makeMenu = { NSHostingMenu(rootView: items()) }
    }

    final class CatcherView: NSView {
        var makeMenu: (() -> NSMenu)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent, Self.opensMenu(event) else { return nil }
            return super.hitTest(point)
        }

        static func opensMenu(_ event: NSEvent) -> Bool {
            event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        }

        // Works on the first click, also when the popover isn't the key window.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func rightMouseDown(with event: NSEvent) { open(event) }
        override func mouseDown(with event: NSEvent) { open(event) }

        private func open(_ event: NSEvent) {
            guard let menu = makeMenu?() else { return }
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}

/// The menu items for a message's text or a caption: its first link, and copying all of it.
struct MessageTextItems: View {
    let text: String
    let truncated: Bool
    let readAll: () async -> String?

    var body: some View {
        if let link = MessageLinks.firstURL(in: text) {
            Button("Open Link") { NSWorkspace.shared.open(link) }
            Button("Copy Link") { Self.copy(link.absoluteString) }
        }
        if !text.isEmpty {
            Button("Copy Message") {
                Task {
                    // Also the part WhatsApp Web left out.
                    guard truncated else { return Self.copy(text) }
                    guard let whole = await readAll() else { NSSound.beep(); return }
                    Self.copy(Self.trimmed(whole))
                }
            }
        }
    }

    static func trimmed(_ text: String) -> String {
        let invisible = CharacterSet(charactersIn: "\u{200B}\u{200C}\u{200D}\u{200E}\u{200F}\u{2060}\u{FEFF}")
        return text.trimmingCharacters(in: invisible.union(.whitespacesAndNewlines))
    }

    private static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
