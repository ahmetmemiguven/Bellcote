import AppKit
import SwiftUI
import Testing
@testable import Bellcote

@MainActor struct ViewerPanelFocusTests {
    /// With keyboard navigation on, macOS selected Save as the viewer opened. Tab must still reach the buttons.
    @Test func noButtonIsSelectedWhenTheViewerOpens() async throws {
        let message = ChatMessage(id: "a", system: false, outgoing: false, text: "", media: true, time: "12:00",
                                  sender: "Ann", quote: "", status: "", attachment: MessageMedia(kind: .photo))
        let model = MediaViewerModel(loader: { _ in nil })
        let panel = ViewerPanel(model: model, state: AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!), store: MediaStore(), onAction: { _, _ in })
        let popover = GlassPopover(contentViewController: NSHostingController(rootView: EmptyView()),
                                   contentSize: NSSize(width: 420, height: 600))
        defer { panel.window.orderOut(nil) }
        func focus() -> String { panel.window.firstResponder.map { String(describing: type(of: $0)) } ?? "none" }

        for _ in 0..<2 { // the second time with the focus left on a button
            model.open(messageID: "a", messages: [message], chat: "Ann")
            panel.show(beside: popover)
            try await Task.sleep(for: .milliseconds(600))
            #expect(focus() == "RestingFocusView")
            guard NSApp.isFullKeyboardAccessEnabled else { continue }
            // Shift-Tab goes to the last button, Tab from there to the first, and Shift-Tab back to the last.
            var places: [CGFloat] = []
            for shift in [true, false, true] {
                try press(tabWithShift: shift, in: panel.window)
                try await Task.sleep(for: .milliseconds(100))
                #expect(focus() != "RestingFocusView")
                let view = try #require(panel.window.firstResponder as? NSView)
                places.append(view.convert(view.bounds, to: nil).minX)
            }
            #expect(places[0] > places[1] && places[0] == places[2])
            panel.close()
            panel.window.orderOut(nil)
        }
    }

    private func press(tabWithShift shift: Bool, in window: NSWindow) throws {
        let text = shift ? "\u{19}" : "\t"
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: text,
            charactersIgnoringModifiers: text, isARepeat: false, keyCode: 48))
        window.sendEvent(event)
    }
}
