import AppKit
import SwiftUI

// MARK: - Settings tab

/// Child window below the popover, so clicking it doesn't close the popover (`GlassPopover.ownsClick`).
/// It never becomes key, so focus stays in the compose box or the search field.
@MainActor final class SettingsTab {
    var window: NSWindow { panel }

    private let panel: PeekPanel
    private let model = SettingsTabModel()
    private weak var parent: NSWindow?
    private var observers: [NSObjectProtocol] = []

    init(state: AppState, onOpen: @escaping () -> Void) {
        panel = PeekPanel(contentRect: NSRect(origin: .zero, size: SettingsTabLayout.size),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.animationBehavior = .none
        panel.setAccessibilityLabel(String(localized: "Settings"))

        let host = PeekHostingView(rootView: SettingsTabView(state: state, model: model, onOpen: onOpen))
        host.model = model
        panel.contentView = host
    }

    // MARK: Open and close with the popover

    func attach(to parent: NSWindow) {
        self.parent = parent
        model.revealed = false
        place()
        if panel.parent !== parent { parent.addChildWindow(panel, ordered: .below) }
        panel.orderFront(nil)
        observeParent(parent)
    }

    func detach() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        model.revealed = false
    }

    /// A child window doesn't inherit the parent's alpha; follow the popover while it fades or hides.
    var alphaValue: CGFloat {
        get { panel.alphaValue }
        set { panel.alphaValue = newValue }
    }

    func animateAlpha(to value: CGFloat) { panel.animator().alphaValue = value }

    /// The viewer sits above the popover and below the tab. On the same side the tab would be hidden and
    /// unclickable, so it hides on that side while the viewer is open (⌘, and the context menu still work).
    var viewerFrame: CGRect? {
        didSet { if viewerFrame != oldValue { place() } }
    }

    // MARK: Layout

    private func place() {
        guard let parent else { return }
        let screen = (parent.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let placement = SettingsTabLayout.placement(popover: parent.frame, screen: screen,
                                                    stripHeight: PopoverController.stripHeight)
        if model.side != placement.side { model.side = placement.side }
        if panel.frame != placement.frame { panel.setFrame(placement.frame, display: true) }
        // Hidden content stays transparent, and a transparent window lets the mouse through.
        let covered = viewerFrame.map { $0.intersects(placement.frame) } ?? false
        if covered { model.revealed = false }
        panel.contentView?.isHidden = covered
    }

    /// On a popover resize AppKit moves the child window with its origin; re-place it against the top
    /// edge so the tab stays level with the strip.
    private func observeParent(_ parent: NSWindow) {
        guard observers.isEmpty else { return }
        for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
            observers.append(NotificationCenter.default.addObserver(
                forName: name, object: parent, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.place() } })
        }
    }
}

@MainActor @Observable final class SettingsTabModel {
    var side: SettingsTabLayout.Side = .trailing
    var revealed = false
}

private final class PeekPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Accepts the first click (the window isn't key) and tracks the mouse with a tracking area: the thin
/// strip at the popover edge when hidden, the whole panel when revealed.
private final class PeekHostingView: NSHostingView<SettingsTabView> {
    weak var model: SettingsTabModel? {
        didSet { observeModel() }
    }
    private var area: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        guard let model else { return }
        let rect = SettingsTabLayout.hoverRect(in: bounds, side: model.side, revealed: model.revealed)
        let new = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeAlways],
                                 owner: self, userInfo: nil)
        addTrackingArea(new)
        area = new
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        guard event.trackingArea === area else { return }
        model?.revealed = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard event.trackingArea === area else { return }
        model?.revealed = false
    }

    private func observeModel() {
        guard let model else { return }
        withObservationTracking {
            _ = model.side
            _ = model.revealed
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.updateTrackingAreas()
                self.observeModel()
            }
        }
    }
}

// MARK: - View

struct SettingsTabView: View {
    let state: AppState
    let model: SettingsTabModel
    var onOpen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var offset: CGFloat {
        guard !model.revealed else { return 0 }
        let hidden = SettingsTabLayout.hiddenShift
        return model.side == .trailing ? -hidden : hidden
    }

    var body: some View {
        let alignment: Alignment = model.side == .trailing ? .leading : .trailing
        ZStack(alignment: alignment) {
            // Fully transparent pixels pass the mouse to the window below; a faint fill keeps the tracking area.
            Rectangle()
                .fill(Color.black.opacity(0.01))
                .frame(width: model.revealed ? SettingsTabLayout.size.width : SettingsTabLayout.hoverWidth)
            Button(action: onOpen) {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .rotationEffect(.degrees(model.revealed && !reduceMotion ? 0 : -60))
                    .padding(5)
                    .contentShape(Circle())
                    .glassEffect(.regular.interactive(), in: Circle())
                    .contrastBorder(Circle())
            }
            .buttonStyle(.plain)
            .help("Customize (⌘,)")
            .accessibilityLabel("Open the Customization window")
            .padding(model.side == .trailing ? .leading : .trailing, SettingsTabLayout.gap)
            .offset(x: offset)
            .opacity(reduceMotion && !model.revealed ? 0.55 : 1)
        }
        .frame(width: SettingsTabLayout.size.width, height: SettingsTabLayout.size.height,
               alignment: alignment)
        .animation(reduceMotion ? nil : Motion.morph(state.animationCharacter, reduceMotion: false),
                   value: model.revealed)
    }
}

// MARK: - Placement

enum SettingsTabLayout {
    enum Side: Equatable, Sendable { case leading, trailing }

    static let disk: CGFloat = 32
    static let gap: CGFloat = 6
    static let peek: CGFloat = 6
    static let hoverWidth: CGFloat = 14
    static let size = CGSize(width: gap + disk + 4, height: disk + 8)
    static var hiddenShift: CGFloat { gap + disk - peek }

    struct Placement: Equatable {
        var frame: CGRect
        var side: Side
    }

    static func placement(popover: CGRect, screen: CGRect, stripHeight: CGFloat) -> Placement {
        let fitsRight = screen.width <= 0 || popover.maxX + size.width <= screen.maxX
        let side: Side = fitsRight ? .trailing : .leading
        let x = fitsRight ? popover.maxX : popover.minX - size.width
        let y = popover.maxY - stripHeight / 2 - size.height / 2
        return Placement(frame: CGRect(x: x.rounded(), y: y.rounded(),
                                       width: size.width, height: size.height),
                         side: side)
    }

    static func hoverRect(in bounds: CGRect, side: Side, revealed: Bool) -> CGRect {
        guard !revealed else { return bounds }
        let x = side == .trailing ? bounds.minX : bounds.maxX - hoverWidth
        return CGRect(x: x, y: bounds.minY, width: hoverWidth, height: bounds.height)
    }
}
