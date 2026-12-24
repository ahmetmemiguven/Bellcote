import AppKit
import SwiftUI

/// The Welcome window: opens by itself on the first launch and after an update (`OnboardingPlan`), and
/// from the status item menu. Closing it in any way marks this version as seen.
@MainActor final class WelcomeWindowController: NSWindowController, NSWindowDelegate {
    private let state: AppState
    private let providerSection: () -> AnyView?
    /// Whether this is a beta build, asked each time the window opens.
    var isTestBuild: () -> Bool = { false }
    /// Runs after the window closed.
    var onClose: (() -> Void)?

    init(state: AppState, providerSection: @escaping () -> AnyView?) {
        self.state = state
        self.providerSection = providerSection
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.title = String(localized: "Welcome to Bellcote")
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func present(_ mode: OnboardingPlan.Mode) {
        guard let window else { return }
        let view = WelcomeView(state: state, mode: mode, providerSection: providerSection(),
                               showsTestNotes: { [isTestBuild] in OnboardingPlan.showsTestNotes(providerSaysTest: isTestBuild()) },
                               onDone: { [weak window] in window?.performClose(nil) })
        let hosting = NSHostingController(rootView: view)
        // The size comes from the window, not from SwiftUI after it has shown, so it can be centered first.
        hosting.sizingOptions = []
        let wasVisible = window.isVisible
        window.contentViewController = hosting
        // Taller while What's New ends with a permission, so its button shows without scrolling.
        let whatsNewHeight: CGFloat = WhatsNew.introducesMicrophone ? 760 : 540
        if !wasVisible { placeInCenter(window, height: mode == .welcome ? 640 : whatsNewHeight) }
        // A menu bar app is usually inactive; it also needs a key window for sheets the access provider shows.
        SettingsWindowController.showInDock(true)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Fixed size, exactly in the middle of the screen with the pointer (`center()` puts a window above
    /// the middle), and no taller than that screen.
    private func placeInCenter(_ window: NSWindow, height: CGFloat) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        else { window.center(); return }
        let visible = screen.visibleFrame
        let content = NSSize(width: Self.width, height: min(height, visible.height - 80))
        window.setContentSize(content)
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: (visible.midX - size.width / 2).rounded(),
                                      y: (visible.midY - size.height / 2).rounded()))
    }

    static let width: CGFloat = 480

    var isShown: Bool { window?.isVisible ?? false }

    func windowWillClose(_ notification: Notification) {
        OnboardingPlan.markSeen(defaults: .standard)
        onClose?()
    }
}
