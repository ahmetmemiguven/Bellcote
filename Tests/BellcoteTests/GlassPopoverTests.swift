import AppKit
import Testing
@testable import Bellcote

struct GlassPopoverLayoutTests {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)
    private let size = CGSize(width: 420, height: 600)

    @Test func centersUnderTheStatusItem() {
        let anchor = CGRect(x: 900, y: 944, width: 24, height: 24)
        let frame = GlassPopoverLayout.frame(anchor: anchor, screen: screen, size: size)
        #expect(frame.midX == anchor.midX)
        #expect(frame.maxY == anchor.minY - GlassPopoverLayout.gap)
        #expect(frame.size == size)
    }

    @Test func staysInsideTheScreenNearTheRightEdge() {
        let anchor = CGRect(x: 1490, y: 944, width: 20, height: 24)
        let frame = GlassPopoverLayout.frame(anchor: anchor, screen: screen, size: size)
        #expect(frame.maxX == screen.maxX - GlassPopoverLayout.margin)
    }

    @MainActor @Test func childWindowClickKeepsPopoverOpen() {
        let panel = NSWindow()
        let child = NSWindow()
        let stranger = NSWindow()
        panel.addChildWindow(child, ordered: .above)
        defer { panel.removeChildWindow(child) }
        #expect(GlassPopover.ownsClick(in: panel, panel: panel, anchor: nil))
        #expect(GlassPopover.ownsClick(in: child, panel: panel, anchor: nil))
        #expect(GlassPopover.ownsClick(in: stranger, panel: panel, anchor: stranger))
        #expect(!GlassPopover.ownsClick(in: stranger, panel: panel, anchor: nil))
        #expect(!GlassPopover.ownsClick(in: nil, panel: panel, anchor: nil))
    }

    @Test func companionWindowGoesBesideThePopover() {
        let screen = CGRect(x: 0, y: 0, width: 1470, height: 920)
        let popover = CGRect(x: 1040, y: 200, width: 420, height: 712)
        let left = GlassPopoverLayout.beside(popover: popover, screen: screen, size: CGSize(width: 900, height: 600))
        #expect(left?.maxX == 1028 && left?.maxY == 912)
        let nearLeft = CGRect(x: 8, y: 200, width: 420, height: 712)
        #expect(GlassPopoverLayout.beside(popover: nearLeft, screen: screen, size: CGSize(width: 900, height: 600))?.minX == 440)
        let middle = CGRect(x: 525, y: 200, width: 420, height: 712)
        #expect(GlassPopoverLayout.beside(popover: middle, screen: screen, size: CGSize(width: 900, height: 600)) == nil)
    }

    @MainActor @Test func companionWindowAndItsSheetKeepPopoverOpen() {
        let panel = NSWindow()
        let settings = NSWindow()
        let child = NSWindow()
        let stranger = NSWindow()
        settings.addChildWindow(child, ordered: .above)
        defer { settings.removeChildWindow(child) }
        #expect(GlassPopover.ownsClick(in: settings, panel: panel, anchor: nil, companions: [settings]))
        #expect(GlassPopover.ownsClick(in: child, panel: panel, anchor: nil, companions: [settings]))
        #expect(!GlassPopover.ownsClick(in: stranger, panel: panel, anchor: nil, companions: [settings]))
        #expect(!GlassPopover.ownsClick(in: settings, panel: panel, anchor: nil)) // window closed: no companions
    }

    @Test func staysInsideTheScreenNearTheLeftEdge() {
        let anchor = CGRect(x: 4, y: 944, width: 20, height: 24)
        let frame = GlassPopoverLayout.frame(anchor: anchor, screen: screen, size: size)
        #expect(frame.minX == screen.minX + GlassPopoverLayout.margin)
    }
}

@MainActor struct AppearanceLookupTests {
    @Test func frostIsFoundInsideTheGlassContent() {
        let glass = NSGlassEffectView()
        let content = NSView()
        let frost = FrostView(frame: .zero)
        content.addSubview(frost)
        glass.contentView = content
        #expect(AppearanceSync.rootGlass(in: glass) === glass)
        #expect(AppearanceSync.firstView(of: FrostView.self, in: glass) === frost)
        #expect(AppearanceSync.firstView(of: FrostView.self, in: NSView()) == nil)
    }
}

#if !NO_PRIVATE_API
/// The popover is the live preview beside Settings; it must not turn subdued (gray, untinted) when Settings is key.
@MainActor struct GlassPanelTests {
    @Test func appKitStillAsksForTheActiveLook() {
        for name in GlassPanel.activeAppearanceSelectors {
            #expect(NSWindow.instancesRespond(to: NSSelectorFromString(name)), "AppKit no longer has \(name)")
        }
    }

    @Test func panelKeepsTheActiveLookWhenAnotherWindowIsKey() {
        let panel = GlassPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: true)
        #expect(!panel.isKeyWindow)
        for name in GlassPanel.activeAppearanceSelectors {
            let selector = NSSelectorFromString(name)
            typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
            let getter = unsafeBitCast(panel.method(for: selector), to: Getter.self)
            #expect(getter(panel, selector), "\(name) is false for an inactive panel")
        }
    }
}
#endif
