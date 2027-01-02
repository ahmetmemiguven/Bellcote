import AppKit
import SwiftUI

/// Where a photo or video thumbnail is on screen, so the viewer panel can grow out of it (and shrink back into it).
/// The frame is read only when the viewer opens or closes: nothing runs while the chat scrolls.
@MainActor enum ThumbnailFrames {
    private final class Box { weak var view: NSView?; init(_ view: NSView) { self.view = view } }
    private static var views: [String: Box] = [:]

    fileprivate static func register(_ view: NSView, id: String) {
        views = views.filter { $0.value.view != nil }
        views[id] = Box(view)
    }

    fileprivate static func unregister(_ view: NSView, id: String) {
        if views[id]?.view === view { views[id] = nil }
    }

    /// The thumbnail's whole screen rect and the part of it that is drawn, or nil if it isn't in a visible window.
    static func frames(for id: String) -> (thumbnail: CGRect, shown: CGRect, window: CGRect)? {
        guard let view = views[id]?.view, let window = view.window, window.isVisible, window.alphaValue > 0 else {
            return nil
        }
        let thumbnail = window.convertToScreen(view.convert(view.bounds, to: nil))
        let shown = window.convertToScreen(view.convert(view.visibleRect, to: nil))
        return (thumbnail, view.visibleRect.isEmpty ? .zero : shown, window.frame)
    }
}

extension View {
    /// Reports this thumbnail's frame to `ThumbnailFrames` under the message id the viewer opens.
    func thumbnailAnchor(_ id: String) -> some View {
        background(ThumbnailAnchor(id: id).allowsHitTesting(false).accessibilityHidden(true))
    }
}

private struct ThumbnailAnchor: NSViewRepresentable {
    let id: String

    func makeNSView(context: Context) -> AnchorView { AnchorView(id: id) }

    func updateNSView(_ view: AnchorView, context: Context) { view.id = id }

    final class AnchorView: NSView {
        var id: String {
            didSet {
                guard id != oldValue else { return }
                ThumbnailFrames.unregister(self, id: oldValue)
                if window != nil { ThumbnailFrames.register(self, id: id) }
            }
        }

        init(id: String) {
            self.id = id
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { ThumbnailFrames.register(self, id: id) } else { ThumbnailFrames.unregister(self, id: id) }
        }
    }
}
