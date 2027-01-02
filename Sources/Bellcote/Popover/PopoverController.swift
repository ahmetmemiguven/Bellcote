import AppAccess
import AppKit
import SwiftUI

// MARK: - Popover

final class PopoverController: NSViewController {
    private let state: AppState
    private let web: WebController
    private let coordinator: SearchCoordinator
    private let opener: SearchOpener
    private let onHeightChange: (CGFloat) -> Void
    static let stripHeight: CGFloat = 78

    private var currentHeight: CGFloat = PopoverHeight.max
    private var tracker = ContentHeightTracker()
    private var heightPending = false

    init(state: AppState, web: WebController, coordinator: SearchCoordinator, opener: SearchOpener,
         onHeightChange: @escaping (CGFloat) -> Void) {
        self.state = state
        self.web = web
        self.coordinator = coordinator
        self.opener = opener
        self.onHeightChange = onHeightChange
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private weak var nativeShield: NSView?
    private weak var lockOverlay: LockOverlay?
    /// The access provider's card; set before the view loads.
    var lockCard: () -> AnyView = { AnyView(EmptyView()) }

    override func loadView() {
        let root = AccessRootView(frame: NSRect(x: 0, y: 0, width: PopoverHeight.width, height: PopoverHeight.max))
        root.wantsLayer = true
        root.layer?.masksToBounds = true

        // The full-surface glass is outside this view: GlassPopover makes this root the contentView of an
        // NSGlassEffectView. Nothing opaque goes on top; a FrostView backing is added for Frosted, and for every density in light mode.
        // Before login the web view (alpha 1) covers the QR area.
        let frost = FrostView(frame: .zero)
        frost.translatesAutoresizingMaskIntoConstraints = false

        let strip = NSHostingView(rootView: AccessHidden(state: state, content: TopBar(
            state: state,
            coordinator: coordinator,
            opener: opener,
            onClose: { [weak web] in web?.closeChat() },
            onSelect: { [weak web] chat in web?.openChat(chat) },
            onRetry: { [weak web] in web?.reload() }
        )))
        strip.translatesAutoresizingMaskIntoConstraints = false
        // The messages run under the strip; a click or scroll in one of its gaps must not reach them.
        let stripShield = ClickShield()
        stripShield.translatesAutoresizingMaskIntoConstraints = false
        stripShield.addSubview(strip)

        // WhatsApp Web always stays in the window (the page slows down when hidden); it only goes
        // transparent behind the native view. Fixed at 420 × (720 − strip) rather than tracking the popover
        // height, so a resize doesn't relayout the page and leave fewer messages readable.
        addChild(web)
        let webView = web.view
        webView.translatesAutoresizingMaskIntoConstraints = false

        let hosting = NSHostingView(rootView: AccessHidden(state: state, content: ContentRoot(
            state: state,
            web: web,
            opener: opener,
            onContentHeight: { [weak self] height in self?.contentMeasured(height) }
        )))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        // Pinned on all four sides, and the popover height comes from ContentHeightKey. The default sizing
        // options made every layout pass also ask the root for its ideal size, which measured the whole message
        // list (a ScrollView's ideal height is its content's).
        hosting.sizingOptions = []
        let native = ClickShield()
        native.translatesAutoresizingMaskIntoConstraints = false
        native.addSubview(hosting)

        root.addSubview(frost)
        root.addSubview(webView)
        root.addSubview(native)
        root.addSubview(stripShield)
        // Read the card when it is drawn, not now: GlassPopover loads this view before the app delegate
        // sets `lockCard`, so a value captured here would stay the empty default.
        let lock = LockOverlay(state: state, lockCard: { [weak self] in self?.lockCard() ?? AnyView(EmptyView()) })
        lock.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(lock)
        root.overlay = lock
        root.isLocked = { [state] in state.accessPolicy.showsLockCard }
        NSLayoutConstraint.activate([
            lock.topAnchor.constraint(equalTo: root.topAnchor),
            lock.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            lock.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            lock.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            frost.topAnchor.constraint(equalTo: root.topAnchor),
            frost.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            frost.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            frost.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            stripShield.topAnchor.constraint(equalTo: root.topAnchor),
            stripShield.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stripShield.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stripShield.heightAnchor.constraint(equalToConstant: Self.stripHeight),

            strip.topAnchor.constraint(equalTo: stripShield.topAnchor),
            strip.bottomAnchor.constraint(equalTo: stripShield.bottomAnchor),
            strip.leadingAnchor.constraint(equalTo: stripShield.leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: stripShield.trailingAnchor),

            // no bottom constraint: fixed height, clipped when the popover is shorter
            webView.topAnchor.constraint(equalTo: stripShield.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            webView.widthAnchor.constraint(equalToConstant: PopoverHeight.width),
            webView.heightAnchor.constraint(equalToConstant: PopoverHeight.max - Self.stripHeight),

            // Up to the top: the messages run under the strip.
            native.topAnchor.constraint(equalTo: root.topAnchor),
            native.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            native.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            native.trailingAnchor.constraint(equalTo: root.trailingAnchor),

            hosting.topAnchor.constraint(equalTo: native.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: native.bottomAnchor),
            hosting.leadingAnchor.constraint(equalTo: native.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: native.trailingAnchor),
        ])
        view = root
        nativeShield = native
        lockOverlay = lock

        applyLoginVisibility()
        observeState()
    }

    private func applyLoginVisibility() {
        let loggedIn = state.loggedIn
        web.view.alphaValue = loggedIn ? 0 : 1
        nativeShield?.isHidden = !loggedIn
        lockOverlay?.isHidden = !state.accessPolicy.showsLockCard
    }

    /// withObservationTracking fires once, before the change (willSet), so re-read on the main queue and re-arm.
    private func observeState() {
        withObservationTracking {
            _ = state.loggedIn
            _ = state.chats.isEmpty
            _ = state.searchActive
            _ = state.chatReady
            _ = state.current
            _ = state.showsNoChat
            _ = state.access
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.applyLoginVisibility()
                self.scheduleHeight()
                self.observeState()
            }
        }
    }

    // MARK: Height

    private func contentMeasured(_ height: CGFloat) {
        tracker.measured(height, chat: state.current,
                         accepted: state.chatReady || state.searchActive || state.showsNoChat)
        scheduleHeight()
    }

    private func scheduleHeight() {
        guard !heightPending else { return }
        heightPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) { [weak self] in
            guard let self else { return }
            self.heightPending = false
            self.applyHeight()
        }
    }

    private func applyHeight() {
        let input = Self.heightInput(state: state, tracker: tracker)
        guard let height = PopoverHeight.next(current: currentHeight, input: input) else { return }
        currentHeight = height
        onHeightChange(height)
    }

    static func heightInput(state: AppState, tracker: ContentHeightTracker) -> PopoverHeight.Input {
        PopoverHeight.Input(
            loggedIn: state.loggedIn,
            chatsLoaded: !state.chats.isEmpty,
            searchActive: state.searchActive,
            chatReady: state.chatReady,
            noChat: state.showsNoChat,
            chromeHeight: stripHeight,
            contentHeight: tracker.contentHeight(for: state.current)
        )
    }
}

/// Swallows clicks where SwiftUI leaves gaps, so the transparent WhatsApp Web below never gets
/// a click, scroll or drag.
final class ClickShield: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, frame.contains(point) else { return nil }
        return super.hitTest(point) ?? self
    }
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
}
