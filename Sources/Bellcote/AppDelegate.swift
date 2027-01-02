import AppAccess
import AppKit
#if canImport(BellcoteExtras)
import BellcoteExtras
#endif
import Carbon.HIToolbox
import SwiftUI
import os

private let accountLog = Logger(subsystem: AppIdentity.bundleID, category: "account")

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private lazy var popover: GlassPopover = GlassPopover(
        contentViewController: popoverController,
        contentSize: NSSize(width: PopoverHeight.width, height: PopoverHeight.max)
    )
    private var badge = BadgeCounter()
    private var newSenders: [String] = []
    private var senderTitles: [String: String] = [:]
    private var lastHaptic: Date?
    private var stackFocus: Int?
    private var hoverHandler: StatusHoverHandler?
    private var scrollMonitor: Any?
    private var moveMonitors: [Any] = []
    private var hoverInside = false
    private var scrollAccumulator: CGFloat = 0
    private var labelSender: String?
    private var labelGeneration = 0
    private var preview: MessagePreview?
    private var previewGeneration = 0
    /// macOS hid the icon to fit the wider preview or sender label in a full menu bar (next to the
    /// notch, say), so both are dropped until they end and the icon comes back.
    private var flashDoesNotFit = false
    /// The icon was on screen during the current preview or label. Only then can its going off
    /// screen mean it no longer fits; a hidden menu bar (auto-hide, full screen) hides it too.
    private var flashSeenVisible = false
    private var systemColorsObserver: (any NSObjectProtocol)?
    private var statusOcclusionObserver: Any?
    /// Draws the icon, the preview and the avatar stack in glass above the menu bar.
    private lazy var menuGlass = MenuBarGlass()
    /// The chat whose avatar should fly in with the next refresh.
    private var glassArrival: String?
    /// The glass icon is a little wider than the plain one. In a full menu bar macOS hid it for that.
    private var glassDoesNotFit: (content: MenuBarPresentation, until: Date)?
    private var drawn: MenuBarPresentation?
    private let hotKey = GlobalHotKey()
    private var hotKeyUnavailable = false
    private var escapeMonitor: Any?
    #if DEBUG
    private let state = AppState(defaults: DemoMode.isOn ? DemoMode.defaults : .standard)
    #else
    private let state = AppState()
    #endif
    private lazy var notifier = SystemNotifier()
    private var lastReply: Task<Void, Never>?
    private var waitingReplies = 0
    /// Counts the popover's closings, so a banner reply knows whether it is still the one it opened.
    private var popoverSession = 0
    /// The session a banner reply opened; nil once the user is working in the popover.
    private var replySession: Int?
    /// False also while the popover is open only for a banner reply: the other chats' alerts still count then.
    private var userSeesPopover: Bool { popover.isShown && replySession == nil }
    #if canImport(BellcoteExtras)
    private lazy var access: AccessProvider = Extras.makeAccessProvider()
    #else
    private lazy var access: AccessProvider = OpenAccess()
    #endif
    private lazy var updates = UpdateController()
    private lazy var welcomeWindow: WelcomeWindowController = {
        let controller = WelcomeWindowController(state: state,
                                                 providerSection: { [weak self] in self?.access.onboardingSection() })
        // The Dock icon stays while the Settings window is still open.
        controller.onClose = { [weak self] in
            if self?.createdSettingsWindow?.window?.isVisible != true { SettingsWindowController.showInDock(false) }
        }
        controller.isTestBuild = { [weak self] in self?.access.isTestBuild ?? false }
        SettingsWindowController.keepsDockIcon = { [weak controller] in controller?.isShown ?? false }
        return controller
    }()
    private lazy var settingsWindow: SettingsWindowController = makeSettingsWindow()
    /// Set once `settingsWindow` exists, so checks on every click don't create it.
    private weak var createdSettingsWindow: SettingsWindowController?

    /// Closing the window hides the Dock icon, which makes the app inactive for a moment; the popover stays open.
    private func makeSettingsWindow() -> SettingsWindowController {
        let controller = SettingsWindowController(state: state, services: settingsServices)
        createdSettingsWindow = controller
        // With the popover open, the window opens beside it if it would overlap: the popover floats above it.
        controller.placement = { [weak self, weak controller] size in
            guard let self, let window = controller?.window, self.popover.isShown,
                  window.frame.intersects(self.popover.window.frame) else { return nil }
            return self.popover.besideFrame(for: size)
        }
        controller.onWillClose = { [weak self] in
            guard let self, self.popover.isShown else { return }
            GlassPopover.ignoresResignUntil = Date().addingTimeInterval(0.3)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.popover.refocus() }
        }
        return controller
    }

    private lazy var settingsServices = SettingsServices(
        updatesAvailable: updates.isAvailable,
        canCheckForUpdates: { [weak self] in self?.updates.canCheckForUpdates ?? false },
        checkForUpdates: { [weak self] in self?.checkForUpdates() },
        automaticallyChecks: { [weak self] in self?.updates.automaticallyChecks ?? false },
        setAutomaticallyChecks: { [weak self] in self?.updates.automaticallyChecks = $0 },
        applyGlobalShortcut: { [weak self] in self?.registerHotKey() },
        openedMediaBytes: { [weak self] in await self?.web.openedMediaBytes() ?? 0 },
        clearOpenedMedia: { [weak self] sparingHandedOut in
            self?.viewer.close() // it may show one of the files
            await self?.web.clearOpenedMedia(sparingHandedOut: sparingHandedOut)
        },
        logOut: { [weak self] in self?.confirmLogOut() },
        lockCard: { [weak self] in self?.access.lockCard() ?? AnyView(EmptyView()) },
        providerPage: { [weak self] in self?.access.providerPage() }
    )
    private var appearanceSync: AppearanceSync?
    private lazy var viewerModel = MediaViewerModel(loader: { [weak self] item in
        guard let self, let attachment = item.message.attachment else { return nil }
        return await self.web.localFile(for: item.message.id, attachment: attachment)
    })
    private lazy var viewer = ViewerPanel(model: viewerModel, state: state, store: web.media,
                                          onAction: { [weak self] action, message in
                                              self?.web.perform(action, on: message)
                                          })
    private lazy var web = WebController(state: state)
    private lazy var searchCoordinator = SearchCoordinator(
        state: state,
        search: { [web = self.web] query in await web.search(query) },
        clear: { [web = self.web] in web.clearSearch() }
    )
    private lazy var searchOpener = SearchOpener(
        state: state,
        coordinator: searchCoordinator,
        openChat: { [web = self.web] title, done in web.openChat(title: title, completion: done) },
        openSearchResult: { [web = self.web] title, done in web.openSearchResult(title, completion: done) },
        saveLastChat: { chat in
            #if DEBUG
            if DemoMode.isOn { return }
            #endif
            UserDefaults.standard.set(chat, forKey: "lastChat")
        },
        focusComposer: { [web = self.web] in web.focus() },
        beep: { NSSound.beep() }
    )
    private lazy var popoverController: PopoverController = PopoverController(
        state: state,
        web: web,
        coordinator: searchCoordinator,
        opener: searchOpener,
        onHeightChange: { [weak self] height in
            self?.popover.contentSize = NSSize(width: PopoverHeight.width, height: height)
        }
    )

    // MARK: - Launch

    /// A click on the Dock icon (shown while Settings is open), or opening the running app again from
    /// Finder or Spotlight, brings up the Settings window, also from the minimized state. With the menu
    /// bar icon hidden, opening the app again is the only way in, so it first says how to bring the icon back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard statusItem != nil else { return false } // still explaining the key access at launch
        if MenuBarIcon.isHidden(iconOnScreen: statusItemVisible, menuBarShown: NSMenu.menuBarVisible()) {
            showHiddenIconAlert()
        } else {
            settingsWindow.present()
        }
        return false
    }

    /// macOS's own window about the session key can't be given a reason, so Bellcote explains it just before.
    /// Bellcote then asks for the key itself, before the page exists: the page reads the key many times per
    /// load, and each read would open a window of its own. "Allow" covers only one read, so if macOS would
    /// still ask, this is shown once more.
    private func explainKeyAccessIfNeeded() {
        #if DEBUG
        if DemoMode.isOn { return }
        #endif
        state.access = access.state // `startAccess` comes later; it touches the popover
        guard state.accessPolicy.loadsWhatsApp else { return }
        for _ in 0..<2 {
            guard let key = SessionKey.nameIfAccessWillBeAsked() else { return }
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = String(localized: "Bellcote needs access to your WhatsApp session")
            alert.informativeText = String(localized: "macOS will now ask for access to “\(key)”. Bellcote uses this key only to protect your WhatsApp session on this Mac. macOS asks because this copy of Bellcote is signed differently from the one that made the key.\n\nEnter your Mac login password in that window and choose Always Allow. The password goes to macOS; Bellcote never sees it.")
            alert.addButton(withTitle: String(localized: "Continue"))
            alert.addButton(withTitle: String(localized: "Quit Bellcote"))
            if alert.runModal() == .alertSecondButtonReturn { NSApp.terminate(nil) }
            SessionKey.askForAccess()
        }
    }

    private func showHiddenIconAlert() {
        SettingsWindowController.showInDock(true)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = String(localized: "Bellcote's menu bar icon is hidden")
        alert.informativeText = String(localized: "Turn on Bellcote in System Settings → Menu Bar. If the menu bar is full, its icon can also be hidden behind the camera; quitting another menu bar app makes room.")
        alert.addButton(withTitle: String(localized: "Open Menu Bar Settings"))
        alert.addButton(withTitle: String(localized: "Open Settings"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSWorkspace.shared.open(MenuBarIcon.settingsURL)
            if createdSettingsWindow?.window?.isVisible != true, !welcomeWindow.isShown {
                SettingsWindowController.showInDock(false)
            }
        case .alertSecondButtonReturn:
            settingsWindow.present()
        default:
            if createdSettingsWindow?.window?.isVisible != true, !welcomeWindow.isShown {
                SettingsWindowController.showInDock(false)
            }
        }
    }

    /// ⌘Q is in the main menu now; quitting halfway through a logout could leave the local session half deleted.
    func applicationWillTerminate(_ notification: Notification) { web.discardOpenedMediaAtQuit() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard state.loggingOut else { return .terminateNow }
        NSSound.beep()
        return .terminateCancel
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        Task { await LoginItem.shared.refresh() } // for the status item menu
        explainKeyAccessIfNeeded() // before anything touches the popover: that creates the page
        setupStatusItem()
        // A new accent color in System Settings: redraw the icon of the icon fill mode.
        systemColorsObserver = NotificationCenter.default.addObserver(
            forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshStatusItem() }
        }
        _ = updates

        popover.onClose = { [weak self] in self?.popoverDidClose() }
        popover.settingsTab = SettingsTab(state: state, onOpen: { [weak self] in self?.openSettings() })
        popover.companionWindows = { [weak self] in
            guard let window = self?.createdSettingsWindow?.window, window.isVisible else { return [] }
            return [window]
        }
        startAccess()
        _ = popoverController.view // load WhatsApp Web right away so messages arrive while the popover is closed
        appearanceSync = AppearanceSync(state: state, glassRoots: { [weak self] in
            guard let self else { return [] }
            return [self.popover.glass, self.viewer.glass]
        })
        appearanceSync?.onTintChange = { [weak self] in self?.showTintInPopover() }
        setupViewer()

        web.onNeedsWindowChange = { [weak self] needs in self?.popover.setPageHold(needs) }
        popover.setPageHold(web.needsWindow)
        web.onUnreadChange = { [weak self] count in
            guard let self else { return }
            self.badge.update(total: count, popoverOpen: self.userSeesPopover)
            self.refreshStatusItem()
        }
        observeStatusItem()
        web.onNotification = { [weak self] msg in self?.deliver(msg) }
        web.onIncomingInOpenChat = { [weak self] in
            guard let self, self.popover.isShown, self.state.accessPolicy.deliversAlerts else { return }
            self.playHapticIfDue()
        }
        notifier.onReply = { [weak self] key, title, text in self?.replyFromBanner(key: key, title: title, text: text) }
        notifier.onOpen = { [weak self] key, title in self?.openChatFromBanner(key: key, title: title) }

        hotKey.onPress = { [weak self] in self?.hotKeyPressed() }
        registerHotKey()
        setupEscapeKey()
        showWelcomeIfNeeded()

        // Notification Center banners are opt-in (SystemNotifier): new messages show in the menu bar,
        // and the sound is WhatsApp Web's own (the bridge plays it via WebAudio while the popover is closed).

        #if DEBUG
        NotificationCenter.default.addObserver(forName: DevEval.showPopover, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.showPopover() }
        }
        NotificationCenter.default.addObserver(forName: DevEval.closePopover, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.popover.performClose(nil) }
        }
        NotificationCenter.default.addObserver(forName: DevEval.showSettings, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.openSettings() }
        }
        NotificationCenter.default.addObserver(forName: DevEval.simulateIncoming, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.simulateIncomingMessage() }
        }
        NotificationCenter.default.addObserver(forName: DevEval.scripted, object: nil, queue: .main) { [weak self] note in
            let cmd = note.userInfo?["cmd"] as? String ?? ""
            let arg = note.userInfo?["arg"] as? String ?? ""
            MainActor.assumeIsolated { self?.runScripted(cmd, arg) }
        }
        #endif
    }

    #if DEBUG
    /// Debug only: popover actions driven from BELLCOTE_DEV_EVAL_DIR, for recording demo videos.
    /// Text is typed one character at a time so it reads as typing on video.
    private func runScripted(_ cmd: String, _ arg: String) {
        switch cmd {
        case "open-chat":
            web.openChat(title: arg)
        case "search":
            if !state.searchActive { state.beginSearch() }
            typeSlowly(arg) { [weak self] typed in
                guard let self else { return }
                self.state.searchQuery = typed
                self.state.searchSelection = 0
                self.searchCoordinator.queryChanged(typed)
            }
        case "open-result":
            searchOpener.openSelected()
        case "exit-search":
            searchCoordinator.exitSearch()
        case "type":
            let key = state.currentKey ?? state.current
            let start = state.draft(for: key)
            typeSlowly(arg) { [weak self] typed in self?.state.setDraft(start + typed, for: key) }
        case "send":
            let key = state.currentKey ?? state.current
            let text = state.draft(for: key).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let chat = state.current, !text.isEmpty else { return }
            web.send(text, to: chat) { [weak self] result in
                if case .ok = result { self?.state.setDraft("", for: key) }
            }
        case "theme":
            if let mode = ThemeMode(rawValue: arg) { state.themeMode = mode }
        case "tint":
            state.glassTint = arg.isEmpty ? nil : arg
        case "access":
            // open / notStarted / ended, as if the access provider had changed.
            if let new = AccessState(rawValue: arg) { accessChanged(to: new) }
        case "typing":
            // Chat titles, one per line, as if someone were typing there; empty clears it.
            let titles = Set(arg.split(separator: "\n").map(String.init))
            let keys = state.chats.filter { titles.contains($0.title) }.map(\.key)
            state.applyTyping(Dictionary(keys.map { ($0, TypingStatus(kind: .typing)) }, uniquingKeysWith: { a, _ in a }))
        case "click":
            // "x y" in points from the popover's top left corner: a real click through the window's own hit testing.
            let p = arg.split(separator: " ").compactMap { Double($0) }
            guard p.count == 2, let window = web.view.window else { return }
            // Gestures need a press and release that belong together and don't come at the same moment.
            let number = Int(ProcessInfo.processInfo.systemUptime * 10) & 0x7fff
            for (type, delay) in [(NSEvent.EventType.leftMouseDown, 0), (.leftMouseUp, 80)] {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) {
                    guard let event = NSEvent.mouseEvent(
                        with: type, location: NSPoint(x: p[0], y: window.frame.height - p[1]), modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                        eventNumber: number, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) else { return }
                    NSApp.postEvent(event, atStart: false)
                }
            }
        case "scroll":
            // Points to move the message list by; negative goes up to older messages.
            guard let delta = Double(arg), let root = web.view.window?.contentView else { return }
            func scrollViews(in view: NSView) -> [NSScrollView] {
                (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
            }
            guard let list = scrollViews(in: root).max(by: { $0.frame.height < $1.frame.height }) else { return }
            let clip = list.contentView
            let bounds = NSRect(x: clip.bounds.minX, y: clip.bounds.minY + delta, width: clip.bounds.width, height: clip.bounds.height)
            clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
            list.reflectScrolledClipView(clip)
        case "settings":
            state.settingsCategoryRequest = SettingsCategory(rawValue: arg)
            settingsWindow.present()
        case "menu-bar-mode":
            if let mode = NotificationMode(rawValue: arg) { state.notificationMode = mode }
        case "density":
            if let percent = Double(arg) { state.glassDensity = GlassDensity(percent: percent) }
        case "popover-interrupt":
            // Opens, closes and opens again, each before the last one has finished.
            // "esc": one close the way the Esc key does it, which also hides the app.
            if arg == "esc" { return closePopoverReturningFocus() }
            showPopover()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in self?.popover.performClose(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self] in self?.showPopover() }
        case "welcome":
            showWelcome(arg == "whatsNew" ? .whatsNew : .welcome)
        default:
            break
        }
    }

    private func typeSlowly(_ text: String, step: @escaping (String) -> Void) {
        let chars = Array(text)
        for i in chars.indices {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(70 * (i + 1))) {
                step(String(chars[...i]))
            }
        }
    }
    #endif

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.image = Self.statusIcon()
        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(statusClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        setupHover(on: button)
        statusOcclusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let window = note.object as? NSWindow,
                      window === self.statusItem.button?.window else { return }
                if self.statusItemVisible { self.flashSeenVisible = true }
                self.dropPreviewIfHidden()
                // Hidden right after the glass took over: without this the two icons would take turns forever.
                if !self.statusItemVisible, self.menuGlass.justBegan, let drawn = self.drawn {
                    self.glassDoesNotFit = (drawn, Date().addingTimeInterval(60))
                }
                // A hidden menu bar (full screen, auto-hide) takes the glass with it, and a shown one brings it back.
                self.refreshStatusItem()
            }
        }
        popover.onGather = { [weak self] in self?.viewer.close() }
        popover.flowHome = { [weak self] in self?.menuGlass.pillFrame }
        popover.flowAnchor = { [weak self] in self?.menuGlass.settledFrame }
        // A second display or Reduce Motion / Transparency gives the real icon back at once.
        for (center, name) in [(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification),
                               (NSWorkspace.shared.notificationCenter,
                                NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshStatusItem() }
            }
        }
        StatusDropSpring.install(on: button) { [weak self] in
            guard let self, !self.popover.isShown else { return }
            self.showPopover()
        }
    }

    /// The status bar button can't be subclassed, so this uses a tracking area plus a local scroll monitor.
    private func setupHover(on button: NSStatusBarButton) {
        let handler = StatusHoverHandler()
        handler.view = button
        handler.onMove = { [weak self, weak button] point in
            guard let self, let button else { return }
            let count = self.currentAvatarCount
            guard count > 1 else { return self.setStackFocus(nil) }
            let imageWidth = AvatarStackLayout.width(count: count, size: 18)
            let originX = (button.bounds.width - imageWidth) / 2
            self.setStackFocus(AvatarStackLayout.index(forX: point.x - originX, count: count, size: 18))
        }
        handler.onExit = { [weak self] in
            self?.scrollAccumulator = 0
            self?.setStackFocus(nil)
        }
        hoverHandler = handler
        button.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: handler, userInfo: nil))

        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak button] event in
            guard let self, let button, event.window === button.window,
                  self.currentAvatarCount > 1 else { return event }
            let dx = event.scrollingDeltaX != 0 ? event.scrollingDeltaX : event.scrollingDeltaY
            self.scrollAccumulator += dx
            let threshold: CGFloat = 8
            if abs(self.scrollAccumulator) >= threshold {
                let steps = Int(self.scrollAccumulator / threshold)
                self.scrollAccumulator -= CGFloat(steps) * threshold
                let next = AvatarStackLayout.moved(focus: self.stackFocus, by: steps,
                                                   count: self.currentAvatarCount)
                self.setStackFocus(next)
            }
            return nil
        }
    }

    /// While the app is inactive (usual for a menu bar app) the tracking area sends no mouseMoved, so
    /// global and local monitors read the movement. The global one wakes Bellcote on every mouse move
    /// anywhere, so both run only while there are avatars to hover over.
    private func updateMoveMonitors() {
        let needed = currentAvatarCount > 1
        guard needed == moveMonitors.isEmpty else { return }
        if needed {
            moveMonitors = [
                NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.trackPointer() },
                NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] in self?.trackPointer(); return $0 },
            ].compactMap { $0 }
        } else {
            moveMonitors.forEach(NSEvent.removeMonitor)
            moveMonitors = []
            hoverInside = false
            scrollAccumulator = 0
            stackFocus = nil
        }
    }

    /// Focus updates while the pointer is over the button's window and resets when it leaves.
    private func trackPointer() {
        guard let button = statusItem.button, let window = button.window else { return }
        let mouse = NSEvent.mouseLocation
        if window.frame.contains(mouse) {
            hoverInside = true
            hoverHandler?.onMove?(button.convert(window.convertPoint(fromScreen: mouse), from: nil))
        } else if hoverInside {
            hoverInside = false
            hoverHandler?.onExit?()
        }
    }

    private var currentAvatarCount: Int {
        // The preview narrows the stack to one avatar; the whole icon then opens that chat.
        guard preview == nil, state.notificationMode == .avatar, shownUnread > 0 else { return 0 }
        return min(newSenders.count, MenuBarPresentation.maxAvatars)
    }

    private func setStackFocus(_ index: Int?) {
        guard stackFocus != index else { return }
        stackFocus = index
        refreshStatusItem()
    }

    /// Must be a black-on-transparent PNG so macOS tints it for light and dark menu bars.
    /// Falls back to a system symbol if the file is missing.
    private static func statusIcon() -> NSImage? {
        let image = Bundle.main.image(forResource: "StatusIcon")
            ?? NSImage(systemSymbolName: "bubble.left.and.bubble.right.fill",
                       accessibilityDescription: "Bellcote")
        image?.size = NSSize(width: 18, height: 18)
        image?.isTemplate = true
        return image
    }

    /// The icon in the system accent color, for the icon fill mode. macOS ignores `contentTintColor` on a status
    /// item and draws a template in the menu bar's own color, so the color is part of a non-template image.
    private static func accentedStatusIcon() -> NSImage? {
        statusIcon().map { tinted($0, with: .controlAccentColor) }
    }

    /// `mask`'s shape in `color`. The color is resolved on every draw, so it follows the appearance it is drawn in.
    static func tinted(_ mask: NSImage, with color: NSColor) -> NSImage {
        let image = NSImage(size: mask.size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // Its own layer, so the color fills only the icon and not what is already drawn below it.
            context.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
            mask.draw(in: rect)
            color.setFill()
            rect.fill(using: .sourceAtop)
            context.endTransparencyLayer()
            return true
        }
        image.isTemplate = false
        return image
    }

    /// A hidden Edit menu so ⌘C / ⌘V / ⌘A work in a menu bar app.
    /// macOS shows this menu while Bellcote is in the Dock (the Settings window is open). Its key
    /// equivalents also work in the popover. Close and Minimize go to the key window; the borderless popover
    /// has neither, so there they only beep.
    private func setupMainMenu() {
        let main = NSMenu()

        let appMenu = NSMenu(title: "Bellcote")
        appMenu.addItem(withTitle: String(localized: "About Bellcote"),
                        action: #selector(showAbout), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        if UpdateController.isCompiledIn {
            appMenu.addItem(withTitle: String(localized: "Check for Updates…"),
                            action: #selector(checkForUpdates), keyEquivalent: "").target = self
        }
        appMenu.addItem(withTitle: String(localized: "Settings…"),
                        action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "Hide Bellcote"),
                        action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: String(localized: "Hide Others"),
                                         action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: String(localized: "Show All"),
                        action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "Quit Bellcote"),
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        Self.add(appMenu, to: main)

        let edit = NSMenu(title: String(localized: "Edit", comment: "Main menu title."))
        edit.addItem(withTitle: String(localized: "Undo", comment: "Edit menu."), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: String(localized: "Redo", comment: "Edit menu."),
                                action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: String(localized: "Cut", comment: "Edit menu."), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: String(localized: "Copy", comment: "Edit menu."), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: String(localized: "Paste", comment: "Edit menu."), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: String(localized: "Select All", comment: "Edit menu."),
                     action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        Self.add(edit, to: main)

        let window = NSMenu(title: String(localized: "Window", comment: "Main menu title."))
        window.addItem(withTitle: String(localized: "Minimize", comment: "Window menu."),
                       action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: String(localized: "Zoom", comment: "Window menu."),
                       action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(withTitle: String(localized: "Close", comment: "Window menu."),
                       action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        Self.add(window, to: main)
        NSApp.windowsMenu = window

        let help = NSMenu(title: String(localized: "Help", comment: "Main menu title."))
        help.addItem(withTitle: String(localized: "How to Use Bellcote"),
                     action: #selector(openGuide), keyEquivalent: "").target = self
        help.addItem(withTitle: String(localized: "Welcome & What's New"),
                     action: #selector(openWelcome), keyEquivalent: "").target = self
        help.addItem(withTitle: SupportLinks.repository == nil ? String(localized: "Bellcote Website")
                                                               : String(localized: "Bellcote on GitHub"),
                     action: #selector(openRepository), keyEquivalent: "").target = self
        Self.add(help, to: main)
        NSApp.helpMenu = help

        NSApp.mainMenu = main
    }

    private static func add(_ menu: NSMenu, to main: NSMenu) {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        main.addItem(item)
    }

    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: SupportLinks.repository == nil
                                         ? String(localized: "A native menu bar client for WhatsApp.")
                                         : String(localized: "A native menu bar client for WhatsApp. Free and open source."),
                                         attributes: [.font: NSFont.systemFont(ofSize: 11),
                                                      .foregroundColor: NSColor.secondaryLabelColor]),
        ])
    }

    /// Main menu items validate here (the status item menu sets its own state and doesn't autoenable).
    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(checkForUpdates) { return updates.isAvailable && updates.canCheckForUpdates }
        return true
    }

    @objc private func openRepository() {
        if let url = SupportLinks.repository ?? SupportLinks.website { NSWorkspace.shared.open(url) }
    }

    // MARK: - Menu bar

    /// A Notification Center banner was clicked: open the popover on that chat, as clicking its avatar does.
    /// Reads the access provider's state before WhatsApp Web is first loaded, then follows its changes.
    private func startAccess() {
        OnboardingRequest.open = { [weak self] in self?.showWelcome(.welcome) }
        popoverController.lockCard = { [weak self] in self?.access.lockCard() ?? AnyView(EmptyView()) }
        state.access = access.state
        access.onChange = { [weak self] new in self?.accessChanged(to: new) }
        PopoverHold.adjust = { GlassPopover.providerHolds = max(0, GlassPopover.providerHolds + $0) }
        access.activate()
    }

    private func accessChanged(to new: AccessState) {
        guard new != state.access else { return }
        state.access = new
        web.accessChanged(state.accessPolicy)
        if !state.accessPolicy.allowsChatActions {
            viewer.close()
        }
        if !state.accessPolicy.deliversAlerts {
            preview = nil
            newSenders = []
            labelSender = nil
            labelGeneration += 1
            if state.systemNotifications { notifier.removeDelivered() }
        }
        refreshStatusItem()
    }

    private func openChatFromBanner(key: String, title: String) {
        guard state.accessPolicy.allowsChatActions else { showPopover(); return }
        let chat = state.chats.first(where: { $0.key == key }) ?? state.chats.first(where: { $0.title == title })
        let shownTitle = chat?.title ?? (title.isEmpty ? key : title)
        if !popover.isShown {
            web.skipNextAutoOpen()
            showPopover()
        }
        web.openChat(title: shownTitle, key: chat?.jid ?? (key == shownTitle ? "" : key))
    }

    /// Replies run one after another: they share the page's one open chat and compose box.
    private func replyFromBanner(key: String, title: String, text: String) {
        let reply = BannerReply(key: key, title: title, text: text)
        waitingReplies += 1
        let previous = lastReply
        lastReply = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            await self.deliver(reply)
            self.waitingReplies -= 1
            if self.waitingReplies == 0 { await self.closeAfterReplies(to: reply) }
        }
    }

    private func deliver(_ reply: BannerReply) async {
        let shownTitle = state.chats.first(where: { $0.key == reply.key })?.title ?? reply.title
        // Opening another chat would throw an unfinished recording away.
        if web.recorder.isActive, !web.recorder.isFor(title: shownTitle, key: reply.key) {
            replyFailed(reply, String(localized: "Your reply wasn't sent because a voice message is being recorded · it's in the chat's message box"))
            return
        }
        // Another chat on the page would make the files being sent fail.
        if web.media.upload.isSending {
            replyFailed(reply, String(localized: "Your reply wasn't sent because files are being sent · it's in the chat's message box"))
            return
        }
        if !popover.isShown {
            replySession = popoverSession
            web.holdsPageInactive = true
            web.skipNextAutoOpen()
            showPopover(forReplyTo: reply.key)
        }
        let session = popoverSession
        let sent = await reply.run(state: state, actions: BannerReply.Actions(
            isLive: { [weak self] in
                guard let self else { return false }
                return self.popover.window.isKeyWindow && self.state.showsChatStrip && !self.state.chats.isEmpty
                    && !self.web.isSendingText && !self.web.media.upload.isSending
            },
            // Closed or reopened by the user: don't switch chats under them.
            isAbandoned: { [weak self] in
                guard let self else { return true }
                return !self.popover.isShown || self.popoverSession != session
            },
            openChat: { [weak self] in
                guard let self else { return false }
                let opened = await withCheckedContinuation { done in
                    self.web.openChat(title: shownTitle, key: reply.key) { done.resume(returning: $0) }
                }
                if !opened { self.web.holdsPageInactive = false } // the next try goes through an active page
                return opened
            },
            send: { [weak self] text, title in
                guard let self else { return false }
                self.web.holdsPageInactive = false // the reply's chat is open, and answering it reads it
                return await withCheckedContinuation { done in
                    self.web.send(text, to: title, key: reply.key) { done.resume(returning: $0 == .ok) }
                }
            }))
        if !sent { replyFailed(reply, String(localized: "Your reply wasn't sent · it's in the chat's message box")) }
    }

    private func replyFailed(_ reply: BannerReply, _ reason: String) {
        reply.keepAsDraft(in: state)
        NSSound.beep()
        if popover.isShown {
            keepPopoverOpen() // so the user sees it
        }
        if popover.isShown, !web.media.upload.isSending {
            web.media.upload = .failed("\(reply.title): \(reason)")
        } else {
            notifier.postReplyFailed(key: reply.key, title: reply.title, reason: reason)
        }
    }

    /// The user is working in a popover that opened only for a reply.
    private func keepPopoverOpen() {
        replySession = nil
        web.holdsPageInactive = false
        acknowledgeAlerts()
    }

    /// A popover opened only to send goes away again, unless the user went on in it.
    private func closeAfterReplies(to reply: BannerReply) async {
        guard let session = replySession, session == popoverSession, popover.isShown else { return }
        try? await Task.sleep(for: .seconds(1))
        guard waitingReplies == 0, popover.isShown, session == popoverSession, replySession == session else { return }
        guard state.currentKey == reply.key, state.draft(for: reply.key).isEmpty, !state.searchActive,
              web.media.pendingSend == nil, !web.recorder.isActive else {
            keepPopoverOpen()
            return
        }
        let otherWindow = NSApp.windows.contains { $0 !== popover.window && $0.isVisible && $0.styleMask.contains(.titled) }
        if otherWindow { popover.performClose(nil) } else { closePopoverReturningFocus() }
    }

    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu(sender)
        } else if !popover.isShown, let key = preview?.key ?? hoveredStackKey {
            let chat = state.chats.first(where: { $0.key == key })
            let title = chat?.title ?? senderTitles[key] ?? key
            web.skipNextAutoOpen() // so auto-opening the last chat doesn't race the clicked one
            showPopover()
            web.openChat(title: title, key: chat?.jid ?? (key == title ? "" : key))
        } else {
            togglePopover()
        }
    }

    private var hoveredStackKey: String? {
        let count = currentAvatarCount
        guard count > 0 else { return nil }
        let visible = Array(newSenders.suffix(MenuBarPresentation.maxAvatars))
        if count == 1 { return visible.last }
        guard let i = stackFocus, visible.indices.contains(i) else { return nil }
        return visible[i]
    }

    private var hoveredStackTitle: String? {
        hoveredStackKey.map(senderTitle(forKey:))
    }

    private func senderTitle(forKey key: String) -> String {
        state.chats.first(where: { $0.key == key })?.title ?? senderTitles[key] ?? key
    }

    private func togglePopover() {
        popover.isShown ? popover.performClose(nil) : showPopover()
    }

    // MARK: - Keyboard

    private func registerHotKey() {
        let shortcut = state.globalShortcut
        hotKeyUnavailable = !hotKey.register(shortcut) && shortcut != .off
        state.globalShortcutUnavailable = hotKeyUnavailable
    }

    private func hotKeyPressed() {
        if popover.isShown { closePopoverReturningFocus() } else { showPopover() }
    }

    private func closePopoverReturningFocus() {
        popover.performClose(nil)
        NSApp.hide(nil)
    }

    /// Works the same whichever view gets the event. While an input method (e.g. Japanese) is
    /// composing, Esc is left to it.
    private func setupEscapeKey() {
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popover.isShown, let window = event.window,
                  window === self.popover.window || window === self.viewer.window else { return event }
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                .subtracting([.capsLock, .numericPad, .function])
            guard modifiers.isEmpty else { return event }
            if window === self.viewer.window, self.viewer.isShown {
                switch Int(event.keyCode) {
                case kVK_LeftArrow: self.viewerModel.previous(); return nil
                case kVK_RightArrow: self.viewerModel.next(); return nil
                default: break
                }
            }
            guard event.keyCode == UInt16(kVK_Escape) else { return event }
            if let editor = window.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
            switch KeyboardNav.escapeAction(searchActive: self.state.searchActive,
                                            replyActive: self.state.currentReply != nil,
                                            viewerOpen: self.viewer.isShown,
                                            sendPending: self.web.media.pendingSend != nil,
                                            linkPending: self.web.media.pendingLink != nil) {
            case .exitSearch:
                self.searchCoordinator.exitSearch()
                self.web.focus()
            case .cancelReply:
                self.state.setReply(nil)
                self.web.focus()
            case .closeViewer:
                self.closeViewerReturningFocus()
            case .cancelSend:
                self.web.media.cancelPendingSend()
                self.web.focus()
            case .cancelLink:
                self.web.media.pendingLink = nil
            case .closePopover:
                self.closePopoverReturningFocus()
            }
            return nil
        }
    }

    /// The user sees the chats now, so nothing counts as new any more.
    private func acknowledgeAlerts() {
        badge.acknowledge()
        newSenders = []
        senderTitles = [:]
        stackFocus = nil
        preview = nil
        if state.systemNotifications { notifier.removeDelivered() }
        refreshStatusItem()
    }

    /// `forReplyTo`: opened for a moment to send a banner reply, so the other chats' alerts stay.
    private func showPopover(forReplyTo replyKey: String? = nil) {
        guard let button = statusItem.button else { return }
        if !popover.isShown {
            popover.flowSource = menuGlass.pillFrame // before the alerts are acknowledged, which empties it
            if popover.flowSource != nil, popover.flows { menuGlass.handOver() }
        }
        if let replyKey {
            newSenders.removeAll { $0 == replyKey }
            stackFocus = nil
            if preview?.key == replyKey { preview = nil }
            notifier.removeDelivered(chat: replyKey)
            refreshStatusItem()
        } else {
            keepPopoverOpen()
        }
        // Activate first so the panel can become key (compose box).
        NSApp.activate(ignoringOtherApps: true)
        if !popover.isShown {
            popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            popover.show(relativeTo: button)
        }
        web.isVisible = true
        web.focus()
    }

    private func popoverDidClose() {
        popoverSession += 1
        replySession = nil
        web.media.pendingLink = nil
        viewer.close()
        if state.searchActive { badge.popoverClosedDuringSearch() }
        web.isVisible = false
        web.holdsPageInactive = false
        if state.searchActive { searchCoordinator.exitSearch() }
    }

    private func showContextMenu(_ button: NSStatusBarButton) {
        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "Refresh", comment: "Status item menu: reload WhatsApp Web."), action: #selector(reload), keyEquivalent: "r").target = self
        let login = menu.addItem(withTitle: String(localized: "Launch at Login"), action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        // The last known state; the answer corrects it while the menu is open.
        login.state = LoginItem.shared.isEnabled == true ? .on : .off
        Task {
            await LoginItem.shared.refresh()
            login.state = LoginItem.shared.isEnabled == true ? .on : .off
        }
        let modeItem = menu.addItem(withTitle: String(localized: "Notification Mode"), action: nil, keyEquivalent: "")
        let modeMenu = NSMenu()
        for mode in Self.menuModes {
            let item = modeMenu.addItem(withTitle: mode.displayName, action: #selector(pickMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = state.notificationMode == mode ? .on : .off
        }
        modeItem.submenu = modeMenu
        let shortcutItem = menu.addItem(withTitle: String(localized: "Shortcut"), action: nil, keyEquivalent: "")
        let shortcutMenu = NSMenu()
        for shortcut in GlobalShortcut.allCases {
            let item = shortcutMenu.addItem(withTitle: shortcut.displayName,
                                            action: #selector(pickShortcut(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = shortcut.rawValue
            item.state = state.globalShortcut == shortcut ? .on : .off
        }
        if hotKeyUnavailable {
            shortcutMenu.addItem(.separator())
            let warning = shortcutMenu.addItem(
                withTitle: String(localized: "\(state.globalShortcut.displayName) is in use by another app"),
                action: nil, keyEquivalent: "")
            warning.isEnabled = false
        }
        shortcutItem.submenu = shortcutMenu
        #if DEBUG
        if web.demo != nil {
            menu.addItem(withTitle: "Simulate Incoming Message", // debug-only demo item, never shipped, so not localized
                         action: #selector(simulateIncomingMessage), keyEquivalent: "").target = self
        }
        #endif
        menu.addItem(.separator())
        addUpdateItems(to: menu)
        menu.addItem(withTitle: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: String(localized: "How to Use Bellcote"), action: #selector(openGuide), keyEquivalent: "").target = self
        menu.addItem(withTitle: String(localized: "Welcome & What's New"), action: #selector(openWelcome), keyEquivalent: "").target = self
        menu.addItem(withTitle: String(localized: "Copy Diagnostic Info", comment: "Status item menu: copies app version, macOS version and crash report names for a bug report."),
                     action: #selector(copyDiagnostics), keyEquivalent: "").target = self
        menu.addItem(.separator())
        let logOut = menu.addItem(withTitle: String(localized: "Log Out of WhatsApp…"),
                                  action: #selector(logOutClicked), keyEquivalent: "")
        logOut.target = self
        logOut.isEnabled = state.loggedIn && !state.loggingOut && !logOutSheetOpen
        menu.addItem(withTitle: String(localized: "Quit Bellcote"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    private func addUpdateItems(to menu: NSMenu) {
        menu.autoenablesItems = false
        guard UpdateController.isCompiledIn else { return }
        let check = menu.addItem(withTitle: String(localized: "Check for Updates…"),
                                 action: #selector(checkForUpdates), keyEquivalent: "")
        check.target = self
        check.isEnabled = updates.isAvailable && updates.canCheckForUpdates
        if !updates.isAvailable {
            check.toolTip = String(localized: "Updates are off in this build")
            return
        }
        let auto = menu.addItem(withTitle: String(localized: "Check for Updates Automatically"),
                                action: #selector(toggleAutomaticUpdateChecks), keyEquivalent: "")
        auto.target = self
        auto.state = updates.automaticallyChecks ? .on : .off
    }

    @objc private func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        updates.checkForUpdates()
    }

    @objc private func toggleAutomaticUpdateChecks() {
        updates.automaticallyChecks.toggle()
    }

    @objc private func reload() { web.reload() }

    @objc private func logOutClicked() { confirmLogOut() }

    /// Read when the status menu is built, so the menu doesn't create the Settings window.
    private var logOutSheetOpen = false

    /// The confirmation is a sheet on the Settings window (Account & System pane). From the status item menu a
    /// menu bar app isn't active, and a free-standing `runModal` alert disappeared at once while its modal
    /// session stayed open; a sheet stays with its window, and the menu can't stack a second one.
    private func confirmLogOut() {
        guard state.loggedIn, !state.loggingOut else { return }
        if popover.isShown { popover.performClose(nil) }
        state.settingsCategoryRequest = .account
        settingsWindow.present()
        guard let window = settingsWindow.window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Log out of WhatsApp?")
        alert.informativeText = String(localized: "Bellcote will stop receiving messages and this Mac will be removed from Linked Devices on your phone. To use Bellcote again, scan the QR code with your phone.")
        alert.addButton(withTitle: String(localized: "Log Out"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.buttons.first?.hasDestructiveAction = true
        logOutSheetOpen = true
        alert.beginSheetModal(for: window) { [weak self] answer in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.logOutSheetOpen = false
                accountLog.notice("log out sheet: \(answer == .alertFirstButtonReturn ? "log out" : "cancel", privacy: .public)")
                // The page may have reloaded or logged out while the sheet was open.
                guard answer == .alertFirstButtonReturn, self.state.loggedIn, !self.state.loggingOut else { return }
                self.state.loggingOut = true
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let outcome = await self.web.logOut()
                    accountLog.notice("log out finished: \(outcome == .signedOut ? "signed out" : "cleared locally", privacy: .public)")
                    self.state.loggingOut = false
                    self.clearAccountIndicators()
                    if outcome == .clearedLocally { self.showLocalLogoutNotice() }
                }
            }
        }
    }

    /// The menu bar must not keep showing the signed-out account's unread count or senders.
    private func clearAccountIndicators() {
        badge = BadgeCounter()
        newSenders = []
        senderTitles = [:]
        labelSender = nil
        stackFocus = nil
        preview = nil
        refreshStatusItem()
    }

    private func showLocalLogoutNotice() {
        settingsWindow.present()
        guard let window = settingsWindow.window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Logged out on this Mac only")
        alert.informativeText = String(localized: "WhatsApp Web didn't confirm the logout, so Bellcote deleted its session on this Mac. On your phone, open WhatsApp → Linked Devices and remove this device.")
        alert.beginSheetModal(for: window)
    }

    @objc private func copyDiagnostics() { Diagnostics.copyToPasteboard(state: state) }

    /// The first launch shows the welcome, an update What's New; demo runs (screenshots) neither.
    private func showWelcomeIfNeeded() {
        #if DEBUG
        if DemoMode.isOn { return }
        #endif
        guard let mode = OnboardingPlan.mode(defaults: .standard) else { return }
        // After the status item is in place, so the window doesn't open before the app has settled.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.showWelcome(mode) }
    }

    private func showWelcome(_ mode: OnboardingPlan.Mode) {
        if popover.isShown { popover.performClose(nil) }
        welcomeWindow.present(mode)
    }

    @objc private func openWelcome() { showWelcome(.welcome) }

    @objc private func openGuide() {
        state.settingsCategoryRequest = .guide
        openSettings()
    }

    private var tintRefocus: DispatchWorkItem?

    /// macOS draws glass untinted in a window without focus, so a tint picked in the Settings window
    /// wouldn't show in the popover. Once the tint stops changing (the color panel sends many), focus the popover.
    private func showTintInPopover() {
        tintRefocus?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.popover.isShown, let key = NSApp.keyWindow, key !== self.popover.window,
                  key === self.createdSettingsWindow?.window || key is NSColorPanel,
                  key.attachedSheet == nil, !(key.firstResponder is NSText) else { return }
            self.popover.refocus()
        }
        tintRefocus = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    /// The popover stays open, so changes made in the Settings window show in it at once.
    @objc private func openSettings() {
        settingsWindow.present()
    }

    @objc private func toggleLogin() {
        Task {
            // Not known yet: macOS hasn't answered, so there is nothing to switch.
            guard let enabled = LoginItem.shared.isEnabled, !LoginItem.shared.isBusy else { NSSound.beep(); return }
            guard let error = await LoginItem.shared.set(!enabled) else { return }
            let alert = NSAlert()
            alert.messageText = String(localized: "Couldn't set Bellcote to launch at login")
            alert.informativeText = String(localized: "Move the app to the Applications folder and try again.\n\n\(error.localizedDescription)")
            alert.runModal()
        }
    }

    private static let menuModes: [NotificationMode] = [.badge, .label, .fill, .avatar]

    @objc private func pickShortcut(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let shortcut = GlobalShortcut(rawValue: raw) else { return }
        state.globalShortcut = shortcut
        registerHotKey()
    }

    @objc private func pickMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = NotificationMode(rawValue: raw) else { return }
        state.notificationMode = mode
    }

    // MARK: - Media viewer

    private func setupViewer() {
        web.openInViewer = { [weak self] message in
            guard let self, self.popover.isShown else { return false }
            self.viewerModel.open(messageID: message.id, messages: self.state.messages,
                                  chat: self.state.messagesChat)
            guard self.viewerModel.isOpen else { return false }
            self.viewer.show(beside: self.popover, from: message.id)
            return true
        }
        popover.onFrameChange = { [weak self] frame in self?.viewer.reposition(popoverFrame: frame) }
        viewer.onRequestClose = { [weak self] in self?.closeViewerReturningFocus() }
        observeViewerMessages()
    }

    private func observeViewerMessages() {
        withObservationTracking {
            _ = state.messages
            _ = state.messagesChat
            _ = state.loggedIn
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                if self.viewerModel.isOpen {
                    self.viewerModel.refresh(messages: self.state.messages, chat: self.state.messagesChat,
                                             loggedIn: self.state.loggedIn)
                    if !self.viewerModel.isOpen { self.closeViewerReturningFocus() }
                }
                self.observeViewerMessages()
            }
        }
    }

    private func closeViewerReturningFocus() {
        viewer.close()
        guard popover.isShown else { return }
        popover.window.makeKey()
        web.focus()
    }

    /// withObservationTracking fires once, so it is re-armed on every change.
    private func observeStatusItem() {
        withObservationTracking {
            _ = state.notificationMode
            _ = state.chats
            _ = state.loggedIn
            _ = state.webChangedParts
            _ = state.showsQR
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                if self.state.showsQR && (!self.newSenders.isEmpty || self.badge.displayed > 0) {
                    self.clearAccountIndicators()
                }
                let unread = Dictionary(self.state.chats.map { ($0.key, $0.unread) },
                                        uniquingKeysWith: { a, _ in a })
                let risen = self.badge.update(chatUnread: unread, popoverOpen: self.userSeesPopover,
                                              openChat: self.openChatKey ?? "")
                // While the popover is open WhatsApp Web posts no notifications, so a message in another
                // chat shows up only as a rising unread count. It still belongs in the menu bar.
                if self.popover.isShown, !risen.isEmpty { self.noteOtherChats(risen) }
                self.refreshStatusItem()
                self.observeStatusItem()
            }
        }
    }

    private func refreshStatusItem() {
        guard let button = statusItem.button else { return }
        updateMoveMonitors()
        let base = MenuBarPresentation.make(
            mode: state.notificationMode,
            unread: shownUnread,
            newSenders: newSenders,
            senderTitles: senderTitles,
            chats: state.chats,
            labelSender: flashDoesNotFit ? nil : labelSender)
        let p = MenuBarPresentation.showing(state.loggedIn && !flashDoesNotFit ? preview : nil, over: base,
                                            mode: state.notificationMode, chats: state.chats)
        if !drawInGlass(p, on: button) {
            button.title = p.title
            if !p.avatars.isEmpty {
                button.image = Self.avatarStack(p.avatars, focus: stackFocus, size: 18)
            } else {
                button.image = p.accented ? Self.accentedStatusIcon() : Self.statusIcon()
            }
        }
        let needsSync = !state.loggedIn
        button.appearsDisabled = needsSync
        let stackTitle = hoveredStackTitle
        if needsSync {
            button.toolTip = String(localized: "WhatsApp isn't connected: click to sync")
        } else if state.webChanged {
            button.toolTip = WebChangedBanner.tooltip(parts: state.webChangedParts)
        } else if let preview {
            button.toolTip = AccessibilityText.openChatAction(senderTitle(forKey: preview.key))
        } else {
            button.toolTip = stackTitle.map(AccessibilityText.openChatAction)
        }
        updateStatusAccessibility(button, presentation: p, stackTitle: stackTitle)
    }

    /// False when the status item has to draw the icon itself.
    private func drawInGlass(_ p: MenuBarPresentation, on button: NSStatusBarButton) -> Bool {
        defer { glassArrival = nil }
        drawn = p
        if let blocked = glassDoesNotFit, blocked.content != p || blocked.until < Date() { glassDoesNotFit = nil }
        guard state.loggedIn, glassDoesNotFit == nil,
              MenuBarGlassPolicy.pill(effects: MenuBarGlassPolicy.effectsNow, displays: NSScreen.screens.count) else {
            menuGlass.release()
            return false
        }
        // The logo and its count sit in the same glass as the avatars, so the icon looks the same in every state.
        return menuGlass.update(.init(avatars: p.avatars, text: p.title), icon: Self.statusIcon(),
                                tint: p.accented ? .controlAccentColor : nil, focus: stackFocus, arrival: glassArrival, on: button)
    }

    private func updateStatusAccessibility(_ button: NSStatusBarButton, presentation p: MenuBarPresentation,
                                           stackTitle: String?) {
        let latest = newSenders.last.map(senderTitle(forKey:)) ?? labelSender
        button.setAccessibilityLabel(AccessibilityText.menuBar(
            unread: shownUnread, latestSender: latest, loggedIn: state.loggedIn))
        if let preview {
            button.setAccessibilityValue(preview.line)
        } else if !p.avatars.isEmpty {
            let names = p.avatars.map(\.title).joined(separator: ", ")
            button.setAccessibilityValue(String(localized: "New messages: \(names)"))
        } else {
            button.setAccessibilityValue(nil)
        }
        let shortcut = state.globalShortcut.displayName
        let openHelp = state.globalShortcut == .off
            ? String(localized: "Click: open Bellcote.")
            : String(localized: "Click: open Bellcote. Shortcut: \(shortcut)")
        button.setAccessibilityHelp(stackTitle.map { String(localized: "Click: \(AccessibilityText.openChatAction($0))") }
            ?? openHelp)
        let actions = p.avatars.reversed().map { chat in
            NSAccessibilityCustomAction(name: AccessibilityText.openChatAction(chat.title)) { [weak self] in
                let title = chat.title, jid = chat.jid
                return MainActor.assumeIsolated {
                    guard let self else { return false }
                    self.showPopover()
                    self.web.openChat(title: title, key: jid)
                    return true
                }
            }
        }
        button.setAccessibilityCustomActions(actions.isEmpty ? nil : actions)
    }

    static func avatarStack(_ chats: [ChatSummary], focus: Int?, size: CGFloat) -> NSImage {
        let step = AvatarStackLayout.step(size: size)
        let width = AvatarStackLayout.width(count: chats.count, size: size)
        let out = NSImage(size: NSSize(width: width, height: size), flipped: false) { _ in
            for i in AvatarStackLayout.drawOrder(count: chats.count, focus: focus) {
                let chat = chats[i]
                let rect = NSRect(x: CGFloat(i) * step, y: 0, width: size, height: size)
                NSGraphicsContext.saveGraphicsState()
                NSBezierPath(ovalIn: rect).addClip()
                if let image = AvatarCache.image(fromDataURL: chat.avatar) {
                    image.draw(in: rect)
                } else {
                    NSColor.systemGray.setFill()
                    rect.fill()
                    let text = NSAttributedString(string: chat.initials, attributes: [
                        .font: NSFont.systemFont(ofSize: size * 0.45, weight: .semibold),
                        .foregroundColor: NSColor.white,
                    ])
                    let ts = text.size()
                    text.draw(at: NSPoint(x: rect.midX - ts.width / 2, y: rect.midY - ts.height / 2))
                }
                NSGraphicsContext.restoreGraphicsState()
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
                ring.lineWidth = 1
                NSColor.black.withAlphaComponent(0.45).setStroke()
                ring.stroke()
            }
            return true
        }
        out.isTemplate = false
        return out
    }

    /// The unread count the menu bar shows (none while locked).
    private var shownUnread: Int { badge.displayed(deliversAlerts: state.accessPolicy.deliversAlerts) }

    private func flashLabel(_ sender: String) {
        guard state.accessPolicy.deliversAlerts else { return }
        // With a preview running, flashPreview has just started the fit check for both.
        if preview == nil { startFitCheck() }
        labelSender = sender.split(separator: " ").first.map(String.init) ?? sender
        labelGeneration += 1
        let generation = labelGeneration
        refreshStatusItem()
        checkFitSoon()
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.labelGeneration == generation else { return }
            self.labelSender = nil
            if self.preview == nil { self.flashDoesNotFit = false }
            self.refreshStatusItem()
        }
    }

    /// Widens the icon with the sender and the start of the message, then goes back to the chosen mode.
    /// A newer message replaces the preview and restarts its timer.
    private func flashPreview(_ msg: IncomingNotification, key: String) {
        guard let seconds = state.menuBarPreviewDuration else { return }
        startFitCheck()
        preview = MessagePreview(key: key, sender: msg.title, text: msg.body)
        previewGeneration += 1
        let generation = previewGeneration
        refreshStatusItem()
        checkFitSoon()
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds)) { [weak self] in
            guard let self, self.previewGeneration == generation, self.preview != nil else { return }
            self.preview = nil
            if self.labelSender == nil { self.flashDoesNotFit = false }
            self.refreshStatusItem()
        }
    }

    private var statusItemVisible: Bool {
        statusItem.button?.window?.occlusionState.contains(.visible) ?? false
    }

    /// A new message gets a fresh try at showing its preview and label.
    private func startFitCheck() {
        flashDoesNotFit = false
        flashSeenVisible = statusItemVisible
    }

    /// The occlusion notification normally comes first; this catches a missed one.
    private func checkFitSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.dropPreviewIfHidden()
        }
    }

    /// A full menu bar has no room for the wider icon, and macOS then hides it altogether.
    /// Going back to the plain icon brings it back; the preview and label stay off until they end.
    private func dropPreviewIfHidden() {
        guard preview != nil || labelSender != nil, flashSeenVisible, !flashDoesNotFit,
              !statusItemVisible else { return }
        flashDoesNotFit = true
        refreshStatusItem()
    }

    #if DEBUG
    /// Demo mode only: a sample chat "receives" a message, as if WhatsApp Web had posted a notification.
    @objc private func simulateIncomingMessage() {
        guard let demo = web.demo, let msg = demo.simulateIncoming() else { return }
        web.onUnreadChange?(demo.unreadChats)
        deliver(msg)
    }
    #endif

    // MARK: - Notifications

    private func playHapticIfDue() {
        let now = Date.now
        if HapticSchedule.shouldPlay(pattern: state.hapticPattern, onlyWhenClosed: state.hapticOnlyWhenClosed,
                                     popoverOpen: userSeesPopover, now: now, lastPlayed: lastHaptic) {
            HapticPlayer.play(state.hapticPattern, strength: state.hapticStrength)
            lastHaptic = now
        }
    }

    /// The open chat in the same key form as `ChatSummary.key`, which the unread counts use.
    private var openChatKey: String? {
        let chats = state.chats
        if let key = state.currentKey, let chat = chats.first(where: { $0.key == key || $0.jid == key }) {
            return chat.key
        }
        return chats.first(where: { $0.title == state.current })?.key ?? state.currentKey
    }

    private func noteOtherChats(_ keys: [String]) {
        guard state.accessPolicy.deliversAlerts else { return }
        playHapticIfDue()
        for key in keys {
            if let chat = state.chats.first(where: { $0.key == key }) { senderTitles[key] = chat.title }
            newSenders = MenuBarPresentation.recording(sender: key, in: newSenders)
        }
        stackFocus = nil
        if let key = keys.last, let title = senderTitles[key] { flashLabel(title) }
    }

    private func deliver(_ msg: IncomingNotification) {
        guard state.accessPolicy.deliversAlerts else { return }
        playHapticIfDue()
        badge.noteIncoming(popoverOpen: userSeesPopover)
        if !userSeesPopover {
            let key = MenuBarPresentation.senderKey(tag: msg.tag, title: msg.title, chats: state.chats)
            senderTitles[key] = msg.title
            newSenders = MenuBarPresentation.recording(sender: key, in: newSenders)
            stackFocus = nil
            glassArrival = key
            if state.systemNotifications {
                notifier.post(msg, key: key, showsPreview: state.notificationPreviews,
                              canReply: !msg.tag.isEmpty && key == msg.tag)
            }
            flashPreview(msg, key: key)
        }
        flashLabel(msg.title)
    }
}

@MainActor final class StatusHoverHandler: NSObject {
    weak var view: NSView?
    var onMove: ((NSPoint) -> Void)?
    var onExit: (() -> Void)?

    // Not an NSResponder, so the selectors AppKit sends must be spelled out (Swift's default would be `mouseMovedWith:`).
    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    @objc(mouseMoved:) func mouseMoved(with event: NSEvent) {
        guard let view else { return }
        onMove?(view.convert(event.locationInWindow, from: nil))
    }
    @objc(mouseExited:) func mouseExited(with event: NSEvent) { onExit?() }
}
