import AppKit
import SwiftUI

// MARK: - Zoomable image

struct ZoomableImage: NSViewRepresentable {
    let image: NSImage

    func makeNSView(context: Context) -> FittingScrollView {
        let scroll = FittingScrollView()
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.allowsMagnification = true
        scroll.minMagnification = 1
        scroll.maxMagnification = 8
        scroll.contentView = CenteringClipView()
        scroll.contentView.drawsBackground = false

        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.setAccessibilityElement(false)
        scroll.documentView = imageView

        let doubleClick = NSClickGestureRecognizer(target: scroll, action: #selector(FittingScrollView.toggleZoom(_:)))
        doubleClick.numberOfClicksRequired = 2
        scroll.addGestureRecognizer(doubleClick)
        return scroll
    }

    func updateNSView(_ scroll: FittingScrollView, context: Context) {
        guard let imageView = scroll.documentView as? NSImageView, imageView.image !== image else { return }
        imageView.image = image
        scroll.magnification = 1
        scroll.fitDocument()
    }
}

final class FittingScrollView: NSScrollView {
    override func layout() {
        super.layout()
        if magnification <= 1.001 { fitDocument() }
    }

    func fitDocument() {
        guard let imageView = documentView as? NSImageView, let size = imageView.image?.size,
              size.width > 0, size.height > 0 else { return }
        let bounds = contentSize
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let fitted = NSSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        if imageView.frame.size != fitted { imageView.setFrameSize(fitted) }
    }

    @objc func toggleZoom(_ recognizer: NSClickGestureRecognizer) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let target: CGFloat = magnification > 1.01 ? 1 : 2
        let point = documentView.map { recognizer.location(in: $0) } ?? .zero
        if reduceMotion {
            setMagnification(target, centeredAt: point)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                animator().setMagnification(target, centeredAt: point)
            }
        }
    }
}

/// Centers a document smaller than the clip view (AppKit pins it to the bottom-left).
final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let doc = documentView else { return rect }
        if rect.width > doc.frame.width { rect.origin.x = (doc.frame.width - rect.width) / 2 }
        if rect.height > doc.frame.height { rect.origin.y = (doc.frame.height - rect.height) / 2 }
        return rect
    }
}
