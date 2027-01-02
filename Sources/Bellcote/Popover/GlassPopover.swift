import AppKit

// MARK: - Glass popover

/// `NSPopover` draws its own opaque background, so glass inside it refracted that instead of the
/// wallpaper. This panel is transparent itself, with an `NSGlassEffectView` as its content view.
/// It mimics the parts of `NSPopover` the app uses and closes like `.transient`.
@MainActor final class GlassPopover {
    let glass = NSGlassEffectView()
    var animates = true
    var onClose: (() -> Void)?
    /// The glass starts to gather back into the icon; `onClose` follows when it is gone.
    var onGather: (() -> Void)?
    var onFrameChange: ((NSRect) -> Void)?
    var contentSize: NSSize {
        didSet { if contentSize != oldValue { applySize() } }
    }
    var isShown: Bool { opened && !closing }
    var window: NSWindow { panel }
    var settingsTab: SettingsTab?
    /// Windows a click in doesn't close the popover (the Settings window, so changes show live here).
    var companionWindows: () -> [NSWindow] = { [] }

    func setAlpha(_ alpha: CGFloat) {
        panel.alphaValue = alpha
        settingsTab?.alphaValue = alpha
    }

    private let panel: GlassPanel
    private let contentViewController: NSViewController
    private weak var anchor: NSView?
    private var monitors: [Any] = []
    private var resignObserver: NSObjectProtocol?
    /// So a reopen during the close animation isn't hidden by the old close.
    private var generation = 0
    private var closing = false
    /// Between `show` and the end of the close; the page hold below doesn't count as shown.
    private var opened = false
    private var wantsPageHold = false
    /// The popover pours out of the icon.
    private let flow: PopoverFlow
    /// What it pours out of, in screen coordinates; the icon itself when nil.
    var flowSource: NSRect?
    /// Where it goes back to when something other than the bare icon is there.
    var flowHome: () -> NSRect? = { nil }
    /// The icon's place at rest, which the popover is centered on.
    var flowAnchor: () -> NSRect? = { nil }

    /// WebKit treats a page whose window is off screen as hidden: `requestAnimationFrame` never fires
    /// and WhatsApp Web stops partway through its startup (measured: 239 MB, 0 % CPU, no chat list until
    /// the popover first opened). While a page loads with the popover closed, the panel stays on screen,
    /// fully transparent and click-through. This is not "shown": `isShown` stays false.
    func setPageHold(_ on: Bool) {
        wantsPageHold = on
        applyPageHold()
    }

    private func applyPageHold() {
        guard !opened else { return }
        if wantsPageHold {
            panel.ignoresMouseEvents = true
            panel.alphaValue = 0
            if !panel.isVisible { panel.orderFrontRegardless() }
        } else if panel.isVisible {
            panel.orderOut(nil)
            panel.alphaValue = 1
            panel.ignoresMouseEvents = false
        }
    }

    init(contentViewController: NSViewController, contentSize: NSSize) {
        self.contentViewController = contentViewController
        self.contentSize = contentSize
        panel = GlassPanel(contentRect: NSRect(origin: .zero, size: contentSize),
                           styleMask: [.borderless],
                           backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // No window shadow: macOS works it out from the rectangular window, not the rounded glass,
        // so it drew a square dark outline around the popover.
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.animationBehavior = .none

        glass.cornerRadius = GlassPopoverLayout.cornerRadius
        let content = contentViewController.view
        content.wantsLayer = true
        content.layer?.cornerRadius = GlassPopoverLayout.cornerRadius
        content.layer?.cornerCurve = .continuous
        content.layer?.masksToBounds = true
        flow = PopoverFlow(panel: panel, glass: glass, content: content)
    }

    /// One that is on its way finishes the way it started.
    var flows: Bool { flow.running || (animates && MenuBarGlassPolicy.effectsNow) }

    private func iconFrame() -> NSRect {
        guard let window = anchor?.window else { return NSRect(x: panel.frame.midX, y: panel.frame.maxY, width: 26, height: 26) }
        return NSRect(x: window.frame.midX - 13, y: window.frame.midY - 13, width: 26, height: 26)
    }

    // MARK: Open and close

    func show(relativeTo anchor: NSView) {
        self.anchor = anchor
        generation += 1
        closing = false
        opened = true
        panel.ignoresMouseEvents = false
        if flows {
            let target = frame(for: contentSize)
            onFrameChange?(target)
            panel.alphaValue = 1
            flow.open(from: flowSource ?? iconFrame(), home: (flowAnchor() ?? iconFrame()).midX, to: target) { [weak self] in
                guard let self, self.isShown else { return }
                self.settingsTab?.alphaValue = 1
                self.settingsTab?.attach(to: self.panel)
            }
            flowSource = nil
            panel.makeKeyAndOrderFront(nil)
            installDismissMonitors()
            return
        }
        panel.setFrame(frame(for: contentSize), display: false)
        onFrameChange?(panel.frame)
        if animates {
            panel.alphaValue = 0
            settingsTab?.alphaValue = 0
            panel.makeKeyAndOrderFront(nil)
            settingsTab?.attach(to: panel)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
                settingsTab?.animateAlpha(to: 1)
            }
        } else {
            panel.alphaValue = 1
            settingsTab?.alphaValue = 1
            panel.makeKeyAndOrderFront(nil)
            settingsTab?.attach(to: panel)
        }
        panel.invalidateShadow()
        installDismissMonitors()
    }

    func performClose(_ sender: Any?) {
        guard isShown else { return }
        removeDismissMonitors()
        closing = true
        let token = generation
        let finish: () -> Void = { [weak self] in
            guard let self, self.generation == token else { return }
            self.closing = false
            self.opened = false
            self.settingsTab?.detach()
            self.settingsTab?.alphaValue = 1
            self.panel.orderOut(nil)
            self.panel.alphaValue = 1
            self.applyPageHold()
            self.onClose?()
        }
        if flows {
            settingsTab?.detach()
            onGather?()
            // Clicks meant for the icon or what is behind must not land on glass that is going away.
            panel.ignoresMouseEvents = true
            finishResize()
            flow.close(to: flowHome() ?? iconFrame(), completion: finish)
            return
        }
        if animates {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.12
                panel.animator().alphaValue = 0
                settingsTab?.animateAlpha(to: 0)
            }, completionHandler: { MainActor.assumeIsolated { finish() } })
        } else {
            finish()
        }
    }

    // MARK: Size and position

    /// Ends a height animation that is still running; through the animator, which would otherwise go on with it.
    private func finishResize() {
        guard !flow.running, panel.frame.size != contentSize else { return }
        var target = panel.frame
        target.origin.y = target.maxY - contentSize.height
        target.size = contentSize
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().setFrame(target, display: false)
        }
        panel.setFrame(target, display: false)
    }

    private func applySize() {
        guard opened else {
            panel.setContentSize(contentSize)
            return
        }
        if flow.running {
            let target = frame(for: contentSize)
            onFrameChange?(target)
            flow.retarget(target)
            return
        }
        var target = panel.frame
        target.origin.y = panel.frame.maxY - contentSize.height
        target.size = contentSize
        onFrameChange?(target)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animates && !reduceMotion {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                context.allowsImplicitAnimation = true
                panel.animator().setFrame(target, display: true)
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated { self?.panel.invalidateShadow() }
            })
        } else {
            panel.setFrame(target, display: true)
            panel.invalidateShadow()
        }
    }

    private func frame(for size: NSSize) -> NSRect {
        guard let anchor, let anchorWindow = anchor.window else {
            return NSRect(origin: panel.frame.origin, size: size)
        }
        var anchorRect = anchorWindow.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        if let settled = flowAnchor() {
            anchorRect.origin.x = settled.minX
            anchorRect.size.width = settled.width
        }
        let screen = (anchorWindow.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        return GlassPopoverLayout.frame(anchor: anchorRect, screen: screen, size: size)
    }

    // MARK: Closing on outside clicks (.transient)

    private func installDismissMonitors() {
        removeDismissMonitors()
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown],
            handler: { [weak self] _ in MainActor.assumeIsolated {
                guard !GlassPopover.isHeld else { return }
                self?.performClose(nil)
            } }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown],
            handler: { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, !GlassPopover.isHeld else { return }
                    // While it opens, the glass covers the icon: a second click there closes it again.
                    if self.flow.running, event.window === self.panel, self.iconFrame().contains(NSEvent.mouseLocation) {
                        return self.performClose(nil)
                    }
                    if let window = event.window,
                       !Self.ownsClick(in: window, panel: self.panel, anchor: self.anchor?.window,
                                       companions: self.companionWindows()) {
                        self.performClose(nil)
                    }
                }
                return event
            }) {
            monitors.append(local)
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                // Losing focus during a file drag (button held) doesn't close: dragging onto the status item opens
                // the popover, and it must stay open until the drop. The first outside click after the drop closes it.
                guard !GlassPopover.dragInProgress, !GlassPopover.isHeld,
                      Date() >= GlassPopover.ignoresResignUntil else { return }
                self?.performClose(nil)
            }
        }
    }

    static func ownsClick(in window: NSWindow?, panel: NSWindow, anchor: NSWindow?, companions: [NSWindow] = []) -> Bool {
        guard let window else { return false }
        if window === panel || window === anchor || window.parent === panel { return true }
        // A companion, its sheets (log out alert) and child windows, and the color panel its tint well opens.
        return companions.contains { $0 === window || $0 === window.sheetParent || $0 === window.parent }
            || (!companions.isEmpty && window is NSColorPanel)
    }

    /// Set while a panel opened from the popover (e.g. the file picker) is up. Such panels can run out of
    /// process (sandbox), so all three close paths check this flag.
    static var holdOpen = false

    /// Losing focus before this moment doesn't close the popover. Hiding the Dock icon when the Settings
    /// window closes makes the app inactive for a moment; the popover stays and takes focus back.
    static var ignoresResignUntil = Date.distantPast

    /// Where a window of `size` can sit next to the open popover without overlapping it: to its left, else
    /// to its right, top-aligned. nil when the popover is closed or neither side has room.
    func besideFrame(for size: NSSize) -> NSRect? {
        guard isShown, let screen = (panel.screen ?? NSScreen.main)?.visibleFrame else { return nil }
        return GlassPopoverLayout.beside(popover: panel.frame, screen: screen, size: size)
    }

    /// Brings the app and the popover back to the front after such a switch.
    func refocus() {
        guard isShown else { return }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    /// Open system panels holding the popover (`PopoverHold`); counted apart from `holdOpen` so they can overlap with it.
    static var providerHolds = 0

    static var isHeld: Bool { holdOpen || providerHolds > 0 }

    static var dragInProgress: Bool { NSEvent.pressedMouseButtons & 1 != 0 }

    private func removeDismissMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
    }
}

/// A borderless panel can't become key by default; the compose box and the search field need it.
final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    #if !NO_PRIVATE_API
    /// The popover stays open beside the Settings window as its live preview. When Settings became key, AppKit drew
    /// every glass in this panel subdued (gray, without the glass tint or the outgoing bubble color), so appearance
    /// changes seemed to do nothing. There is no public switch for a window's active look (NSGlassEffectView has no
    /// `state` like NSVisualEffectView), so the panel always answers that it has it. Only the look changes: key
    /// status, the caret and keyboard input still follow the real key window. If AppKit stops asking, the panel
    /// only goes back to the subdued look; `GlassPanelTests` notices that the selectors are gone.
    /// These are private AppKit methods, so a public-API-only build leaves them out (BELLCOTE_NO_PRIVATE_API) and has
    /// the subdued look while Settings is key.
    @objc func _hasActiveAppearance() -> Bool { true }
    @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }

    static let activeAppearanceSelectors = ["_hasActiveAppearance", "_hasActiveAppearanceIgnoringKeyFocus"]
    #endif
}

enum GlassPopoverLayout {
    static let cornerRadius: CGFloat = 22
    static let gap: CGFloat = 6
    static let margin: CGFloat = 8

    static let besideGap: CGFloat = 12

    static func beside(popover: CGRect, screen: CGRect, size: CGSize) -> CGRect? {
        let y = min(popover.maxY, screen.maxY) - size.height
        guard y >= screen.minY else { return nil }
        let left = popover.minX - besideGap - size.width
        if left >= screen.minX + margin { return CGRect(x: left, y: y, width: size.width, height: size.height) }
        let right = popover.maxX + besideGap
        if right + size.width <= screen.maxX - margin { return CGRect(x: right, y: y, width: size.width, height: size.height) }
        return nil
    }

    static func frame(anchor: CGRect, screen: CGRect, size: CGSize) -> CGRect {
        var x = anchor.midX - size.width / 2
        if screen.width > 0 {
            x = min(max(x, screen.minX + margin), screen.maxX - margin - size.width)
        }
        let top = anchor.minY - gap
        return CGRect(x: x.rounded(), y: (top - size.height).rounded(), width: size.width, height: size.height)
    }
}
