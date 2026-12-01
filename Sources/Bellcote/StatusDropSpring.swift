import AppKit

/// Opens the popover when a file is dragged over the status item: the transient popover closes
/// as soon as the user clicks Finder. Clicks pass through to the button (`hitTest` returns nil).
final class StatusDropSpring: NSView {
    private var onEnter: () -> Void = {}

    @MainActor
    static func install(on button: NSStatusBarButton, onEnter: @escaping () -> Void) {
        let view = StatusDropSpring(frame: button.bounds)
        view.autoresizingMask = [.width, .height]
        view.onEnter = onEnter
        view.registerForDraggedTypes([.fileURL])
        button.addSubview(view)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onEnter()
        return []
    }
}
