import AppKit
import SwiftUI
import Testing
@testable import Bellcote

@MainActor
struct LockOverlayTests {
    /// An overlay that reports a size of its own shrank the popover to the width of its empty card.
    @Test func overlayNeverSizesThePopover() {
        let state = AppState(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let overlay = LockOverlay(state: state, lockCard: { AnyView(EmptyView()) })
        for view in overlay.subviews {
            #expect(view.intrinsicContentSize.width == NSView.noIntrinsicMetric)
            #expect(view.intrinsicContentSize.height == NSView.noIntrinsicMetric)
        }
    }

    /// The web view under the overlay is only transparent, so VoiceOver would still read WhatsApp Web.
    @Test func lockedRootShowsOnlyTheOverlayToAccessibility() {
        var locked = true
        let root = AccessRootView(frame: .zero)
        let web = NSView(), overlay = NSView()
        root.addSubview(web)
        root.addSubview(overlay)
        root.overlay = overlay
        root.isLocked = { locked }
        let lockedChildren = root.accessibilityChildren() ?? []
        #expect(lockedChildren.count == 1)
        #expect((lockedChildren.first as AnyObject?) === overlay)
        locked = false
        #expect((root.accessibilityChildren() ?? []).count != 1 || (root.accessibilityChildren()?.first as AnyObject?) !== overlay)
    }
}
