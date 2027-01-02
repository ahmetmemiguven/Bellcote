import AppKit
import SwiftUI

// MARK: - Media viewer panel

/// Child window of the popover, so it moves and closes with it. Clicking it doesn't close the
/// popover (`GlassPopover.ownsClick`).
@MainActor final class ViewerPanel {
    let glass = NSGlassEffectView()
    var window: NSWindow { panel }
    var isShown: Bool { panel.isVisible && !closing }
    var onRequestClose: (() -> Void)?

    private let panel: GlassPanel
    /// The viewer's SwiftUI content. Hidden while the panel grows out of a thumbnail, so only the glass morphs.
    private let host: NSHostingView<AnyView>
    private let restingFocus = RestingFocusView(frame: .zero)
    private let model: MediaViewerModel
    private let state: AppState
    private weak var popover: GlassPopover?
    private var closing = false
    private var generation = 0
    private var holdingPopover = false

    init(model: MediaViewerModel, state: AppState, store: MediaStore,
         onAction: @escaping (FileAction, ChatMessage) -> Void) {
        self.model = model
        self.state = state
        panel = GlassPanel(contentRect: NSRect(x: 0, y: 0, width: ViewerPanelLayout.width, height: PopoverHeight.max),
                           styleMask: [.borderless], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // see GlassPopover: the window shadow drew a square outline
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.animationBehavior = .none
        panel.setAccessibilityLabel(String(localized: "Media viewer"))

        host = NSHostingView(rootView: AnyView(EmptyView()))
        host.wantsLayer = true
        host.layer?.cornerRadius = GlassPopoverLayout.cornerRadius
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true
        let container = NSView()
        let frost = FrostView(frame: .zero)
        for view in [frost, host] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                view.topAnchor.constraint(equalTo: container.topAnchor),
                view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
        }
        glass.cornerRadius = GlassPopoverLayout.cornerRadius
        container.addSubview(restingFocus)
        glass.contentView = container
        panel.contentView = glass
        panel.initialFirstResponder = restingFocus
        restingFocus.nextKeyView = host

        host.rootView = AnyView(ViewerView(
            model: model, store: store, state: state,
            onAction: onAction,
            onClose: { [weak self] in
                guard let self else { return }
                if let onRequestClose = self.onRequestClose { onRequestClose() } else { self.close() }
            },
            onFullScreenChange: { [weak self] full in self?.fullScreenChanged(full) }
        ))
    }

    // MARK: Open and close

    /// Opens beside the popover. With `thumbnailID` the panel grows out of that thumbnail when it's on screen;
    /// otherwise (and with Reduce Motion) it fades in.
    func show(beside popover: GlassPopover, from thumbnailID: String? = nil) {
        self.popover = popover
        let parent = popover.window
        let target = frame(for: parent.frame, on: parent.screen)
        if isShown {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        generation += 1
        let token = generation
        closing = false
        let style = currentStyle
        let origin = style == .crossfade ? nil : growOrigin(thumbnailID)
        panel.setFrame(origin ?? target, display: false)
        panel.alphaValue = 0
        host.alphaValue = origin == nil ? 1 : 0
        if panel.parent !== parent { parent.addChildWindow(panel, ordered: .above) }
        popover.settingsTab?.viewerFrame = target
        panel.makeFirstResponder(restingFocus) // also after a button had it the last time
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        NSAnimationContext.runAnimationGroup({ context in
            Motion.configure(context, style, opening: true)
            panel.animator().alphaValue = 1
            if origin != nil { panel.animator().setFrame(target, display: true) }
        }, completionHandler: {
            MainActor.assumeIsolated { [weak self] in
                guard let self, self.generation == token, !self.closing, origin != nil else { return }
                // The toolbar (close button) and the photo fade in once the glass is in place.
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.15
                    self.host.animator().alphaValue = 1
                }
            }
        })
    }

    func reposition(popoverFrame: NSRect) {
        guard isShown, let parent = popover?.window else { return }
        let target = frame(for: popoverFrame, on: parent.screen)
        // Through the animator with no duration, so it also replaces a grow still running toward the old frame.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().setFrame(target, display: true)
        }
        popover?.settingsTab?.viewerFrame = target
        panel.invalidateShadow()
    }

    func close() {
        let thumbnailID = model.current?.id
        model.close()
        popover?.settingsTab?.viewerFrame = nil
        if holdingPopover { fullScreenChanged(false) }
        guard isShown else { return }
        closing = true
        let token = generation
        let finish: () -> Void = { [weak self] in
            guard let self, self.generation == token else { return }
            self.closing = false
            self.panel.parent?.removeChildWindow(self.panel)
            self.panel.orderOut(nil)
            self.panel.alphaValue = 1
            self.host.alphaValue = 1
        }
        let style = currentStyle
        if style == .crossfade || popover?.isShown != true {
            finish()
            return
        }
        let origin = growOrigin(thumbnailID)
        host.alphaValue = origin == nil ? 1 : 0
        NSAnimationContext.runAnimationGroup({ context in
            if let origin {
                Motion.configure(context, style, opening: false)
                panel.animator().setFrame(origin, display: true)
            } else {
                context.duration = 0.15
            }
            panel.animator().alphaValue = 0
        }, completionHandler: { MainActor.assumeIsolated { finish() } })
    }

    // MARK: Helpers

    private var currentStyle: Motion.Style {
        Motion.style(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// The thumbnail's screen rect if enough of it shows inside the popover.
    private func growOrigin(_ thumbnailID: String?) -> NSRect? {
        guard let thumbnailID, let parent = popover?.window,
              let frames = ThumbnailFrames.frames(for: thumbnailID), frames.window == parent.frame else { return nil }
        let screen = (parent.screen ?? NSScreen.main)?.frame ?? parent.frame
        return ViewerPanelLayout.growOrigin(thumbnail: frames.thumbnail, shown: frames.shown,
                                            bounds: parent.frame.intersection(screen))
    }

    private func frame(for popoverFrame: NSRect, on screen: NSScreen?) -> NSRect {
        let visible = (screen ?? NSScreen.main)?.visibleFrame ?? .zero
        return ViewerPanelLayout.frame(popover: popoverFrame, screen: visible)
    }

    /// While a video is full screen, hide the popover and this panel (both show on every Space)
    /// without closing the popover.
    private func fullScreenChanged(_ full: Bool) {
        holdPopover(full)
        let alpha: CGFloat = full ? 0 : 1
        panel.alphaValue = alpha
        popover?.setAlpha(alpha)
    }

    private func holdPopover(_ hold: Bool) {
        guard hold != holdingPopover else { return }
        holdingPopover = hold
        GlassPopover.holdOpen = hold
    }
}

/// Holds the keyboard focus when the viewer opens. With keyboard navigation on, macOS would otherwise select the
/// first button (Save) and draw its focus ring; Tab still goes to the buttons from here.
private final class RestingFocusView: NSView {
    override var acceptsFirstResponder: Bool { true }
    override var focusRingType: NSFocusRingType {
        get { .none }
        set {}
    }
    override func isAccessibilityElement() -> Bool { false }

    /// Nothing comes before this view, so Shift-Tab goes back from the first button: to the last one.
    override func keyDown(with event: NSEvent) {
        guard event.charactersIgnoringModifiers == "\u{19}", let window else { return super.keyDown(with: event) }
        window.selectNextKeyView(nil)
        if window.firstResponder !== self { window.sendEvent(event) }
    }
}
