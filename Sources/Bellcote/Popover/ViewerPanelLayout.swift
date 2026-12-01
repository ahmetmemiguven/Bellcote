import CoreGraphics

enum ViewerPanelLayout {
    static let width: CGFloat = 560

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
        return CGRect(x: x.rounded(), y: popover.minY.rounded(), width: w, height: popover.height)
    }
}
