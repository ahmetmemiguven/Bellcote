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

        let host = NSHostingView(rootView: AnyView(EmptyView()))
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
        glass.contentView = container
        panel.contentView = glass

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

    func show(beside popover: GlassPopover) {
        self.popover = popover
        let parent = popover.window
        let target = frame(for: parent.frame, on: parent.screen)
        if isShown {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        generation += 1
        closing = false
        let style = Motion.style(state.animationCharacter,
                                 reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        let slide: CGFloat = style == .crossfade ? 0 : (target.midX < parent.frame.midX ? 14 : -14)
        panel.setFrame(target.offsetBy(dx: slide, dy: 0), display: false)
        panel.alphaValue = 0
        if panel.parent !== parent { parent.addChildWindow(panel, ordered: .above) }
        popover.settingsTab?.viewerFrame = target
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        NSAnimationContext.runAnimationGroup { context in
            switch style {
            case .spring:
                context.duration = 0.35
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.4, 0.64, 1)
            case .smooth:
                context.duration = 0.3
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            case .crossfade:
                context.duration = 0.2
            }
            panel.animator().alphaValue = 1
            panel.animator().setFrame(target, display: true)
        }
    }

    func reposition(popoverFrame: NSRect) {
        guard isShown, let parent = popover?.window else { return }
        let target = frame(for: popoverFrame, on: parent.screen)
        panel.setFrame(target, display: true)
        popover?.settingsTab?.viewerFrame = target
        panel.invalidateShadow()
    }

    func close() {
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
        }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || popover?.isShown != true {
            finish()
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            panel.animator().alphaValue = 0
        }, completionHandler: { MainActor.assumeIsolated { finish() } })
    }

    // MARK: Helpers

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
