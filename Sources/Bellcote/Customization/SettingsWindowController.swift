import AppAccess
import AppKit
import SwiftUI

// MARK: - Settings window

@MainActor struct SettingsServices {
    var updatesAvailable: Bool
    var canCheckForUpdates: () -> Bool
    var checkForUpdates: () -> Void
    var automaticallyChecks: () -> Bool
    var setAutomaticallyChecks: (Bool) -> Void
    var applyGlobalShortcut: () -> Void
    var openedMediaBytes: () async -> Int64 = { 0 }
    var clearOpenedMedia: (_ sparingHandedOut: Bool) async -> Void = { _ in }
    var logOut: () -> Void = {}
    /// The access provider's card, shown at the top of General while the app is locked.
    var lockCard: () -> AnyView = { AnyView(EmptyView()) }
    /// The access provider's own page; nil hides its sidebar entry (the default provider has none).
    var providerPage: () -> ProviderPage? = { nil }
}

@MainActor final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let minSize = NSSize(width: 640, height: 560)
    /// Runs just before the window closes and the Dock icon goes away.
    var onWillClose: (() -> Void)?

    init(state: AppState, services: SettingsServices) {
        let hosting = NSHostingController(rootView: SettingsView(state: state, services: services))
        // Let SwiftUI set only the minimum size, not the window size.
        hosting.sizingOptions = [.minSize]
        let window = NSWindow(contentViewController: hosting)
        window.title = String(localized: "Bellcote Settings")
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.setContentSize(Self.minSize)
        window.contentMinSize = Self.minSize
        window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.moveToActiveSpace)
        window.center()
        window.setFrameAutosaveName(Self.autosaveName)
        hosting.rootView = SettingsView(state: state, services: services,
                                        onClose: { [weak window] in window?.performClose(nil) })
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Called with the window's size before it shows; a frame it returns moves the window there.
    var placement: ((NSSize) -> NSRect?)?
    /// The frame before `placement` moved the window, put back on close (unless the user moved it since).
    /// Autosave is off while the window sits where `placement` put it, so a quit there keeps the user's own.
    private var userFrame: NSRect?
    private var placedFrame: NSRect?
    private static let autosaveName = "BellcoteCustomization"

    /// A menu bar app is usually inactive; without activating, the window would open behind other apps.
    func present() {
        guard let window else { return }
        if let frame = placement?(window.frame.size) {
            userFrame = userFrame ?? window.frame
            window.setFrameAutosaveName("")
            window.setFrame(frame, display: false)
            placedFrame = frame
        }
        Self.showInDock(true)
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    // MARK: Dock icon

    /// Bellcote lives in the menu bar (LSUIElement). While this window is open it also shows in the Dock and
    /// the app switcher, so it can be found again behind other windows; closing it hides the icon.
    /// Whether another window (the Welcome window) still needs the Dock icon when this one closes.
    static var keepsDockIcon: () -> Bool = { false }

    static func showInDock(_ show: Bool) {
        let policy: NSApplication.ActivationPolicy = show ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    func windowWillClose(_ notification: Notification) {
        if let userFrame, let window, placedFrame != nil {
            if window.frame == placedFrame { window.setFrame(userFrame, display: false) }
            window.setFrameAutosaveName(Self.autosaveName) // saves the frame it now has
        }
        userFrame = nil
        placedFrame = nil
        onWillClose?()
        if !Self.keepsDockIcon() { Self.showInDock(false) }
    }
}
