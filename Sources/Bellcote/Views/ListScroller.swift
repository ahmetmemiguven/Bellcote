import AppKit
import SwiftUI

/// Moves the message list straight through its `NSScrollView`. `ScrollPosition` is state of the chat view: each scroll
/// through it builds every drawn bubble again and lands a frame late, so a list that followed the reply bar with it
/// jumped and stalled.
@MainActor final class ListScroller {
    fileprivate(set) weak var marker: NSView?
    /// A step that adds or removes rows is being laid out. Kept here and not in the view's state: that changes
    /// late when it is written during a layout.
    var arranging = false
    var isKeeping: Bool { keeping != nil }
    private var keeping: (from: Place, done: () -> Void)?
    private var keepCount = 0
    private var observer: (document: NSView, token: any NSObjectProtocol)?

    /// Rows are about to go in or out above the screen: when the content's height changes, the list moves by as much,
    /// so what is on screen stays put. Right when the scroll view's document is resized: SwiftUI reports its geometry
    /// sometimes a frame earlier, and not at all for a second change in one frame.
    func keepPlace(done: @escaping () -> Void, unchanged: @escaping () -> Void) {
        guard let document = marker?.enclosingScrollView?.documentView, let place else { return }
        if observer?.document !== document {
            if let observer { NotificationCenter.default.removeObserver(observer.token) }
            document.postsFrameChangedNotifications = true
            let token = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: document,
                                                               queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.resized() }
            }
            observer = (document, token)
        }
        keeping = (place, done)
        keepCount += 1
        // The height may not change at all. The next resize must not count as this one then.
        let count = keepCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, isKeeping, keepCount == count else { return }
            stopKeeping()
            unchanged()
        }
    }

    func stopKeeping() { keeping = nil }

    private func resized() {
        guard let kept = keeping, let now = place, now.height != kept.from.height else { return }
        keeping = nil
        _ = shift(by: now.shiftKeepingRows(from: kept.from))
        kept.done()
    }

    /// Where the list really is; SwiftUI's own scroll geometry can lag behind `shift`.
    struct Place: Equatable {
        /// From the first message.
        var offset: CGFloat
        var height: CGFloat
        var below: CGFloat

        /// How far the list must move so that what is on screen stays put after rows went in or out above it.
        func shiftKeepingRows(from old: Place) -> CGFloat {
            let added = height - old.height
            // No further than the end: a list shorter than the screen can't scroll by all of it.
            if added > 0 { return min(added, max(0, below)) }
            // At its end, a list that got shorter was moved already.
            let from = below < 1 ? max(offset, old.offset) : offset
            return max(0, from + added) - offset
        }
    }

    var place: Place? {
        guard let scroll = marker?.enclosingScrollView, let height = scroll.documentView?.frame.height else { return nil }
        let clip = scroll.contentView, insets = scroll.contentInsets
        return Place(offset: clip.bounds.minY + insets.top, height: height,
                     below: height + insets.bottom - clip.bounds.maxY)
    }

    /// False when the list isn't on screen yet.
    func shift(by delta: CGFloat) -> Bool {
        guard let scroll = marker?.enclosingScrollView else { return false }
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: clip.bounds.minY + delta))
        scroll.reflectScrolledClipView(clip)
        return true
    }
}

/// Goes into the scroll view's content, so `ListScroller` finds the scroll view around it.
struct ListScrollerMarker: NSViewRepresentable {
    let scroller: ListScroller

    func makeNSView(context: Context) -> NSView {
        let view = PassthroughView()
        scroller.marker = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { scroller.marker = view }

    private final class PassthroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
