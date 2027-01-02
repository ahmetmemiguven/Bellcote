import CoreGraphics

enum ViewerPanelLayout {
    static let width: CGFloat = 560

    /// Always the popover's full height, also beside a short chat's small popover: the photo would be small too.
    static let height: CGFloat = PopoverHeight.max

    static func frame(popover: CGRect, screen: CGRect, width: CGFloat = width) -> CGRect {
        let gap = GlassPopoverLayout.gap
        let margin = GlassPopoverLayout.margin
        let minX = screen.minX + margin
        let maxX = screen.maxX - margin
        let w = screen.width > 0 ? min(width, maxX - minX) : width

        let x: CGFloat
        if popover.minX - gap - w >= minX {
            x = popover.minX - gap - w
        } else if popover.maxX + gap + w <= maxX {
            x = popover.maxX + gap
        } else {
            x = min(max(popover.midX - w / 2, minX), maxX - w)
        }
        // Top edges line up; the rest hangs below the popover as far as the screen allows.
        let top = popover.maxY
        let room = screen.height > 0 ? top - (screen.minY + margin) : height
        let h = max(popover.height, min(height, room))
        return CGRect(x: x.rounded(), y: (top - h).rounded(), width: w, height: h)
    }

    /// The frame the panel grows from (and shrinks back to): the thumbnail's screen rect, or nil for a plain fade when
    /// it's unknown, too small, or mostly hidden (clipped by the scroll view, outside the popover).
    /// `shown` is the part of the thumbnail its window actually draws; `bounds` is where it may show at all.
    static func growOrigin(thumbnail: CGRect?, shown: CGRect?, bounds: CGRect) -> CGRect? {
        guard let thumbnail, let shown, thumbnail.width >= 8, thumbnail.height >= 8 else { return nil }
        let visible = shown.intersection(bounds)
        guard !visible.isNull else { return nil }
        let area = thumbnail.width * thumbnail.height
        return visible.width * visible.height >= area / 2 ? thumbnail.integral : nil
    }
}
