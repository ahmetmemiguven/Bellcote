import AppKit
import WebKit
import AppAccess
import os

private let log = Logger(subsystem: AppIdentity.bundleID, category: "bridge")

struct IncomingNotification {
    let id: String
    let title: String
    let body: String
    /// WhatsApp's notification tag: the same as the chat ID in the chat list (verified live).
    var tag: String = ""
}

/// WKUserContentController retains its handler strongly; this weak proxy avoids a cycle.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}

/// The invisible WhatsApp page still gets mouse movement under the native bubbles and would show its
/// elements' `title` tooltips next to the pointer. The page is never shown, so tooltips are off;
/// the native `.help` tooltips are unaffected.
final class QuietWebView: WKWebView {
    override func addToolTip(_ rect: NSRect, owner: Any, userData: UnsafeMutableRawPointer?) -> NSView.ToolTipTag {
        0
    }
    override var toolTip: String? {
        get { nil }
        set {}
    }
}

final class WebController: NSViewController, WKScriptMessageHandler, WKNavigationDelegate,
                           WKUIDelegate, WKDownloadDelegate {
    var onUnreadChange: ((Int) -> Void)?
    /// Called when the page starts or stops needing an on-screen window (see `GlassPopover.setPageHold`).
    var onNeedsWindowChange: ((Bool) -> Void)?
    var onNotification: ((IncomingNotification) -> Void)?
    /// A new incoming message showed up in the chat that's already open (WhatsApp Web posts no notification for it).
    var onIncomingInOpenChat: (() -> Void)?
    var openInViewer: ((ChatMessage) -> Bool)?

    let state: AppState
    let media = MediaStore()
    var downloadTargets: [ObjectIdentifier: (name: String, url: URL)] = [:]
    /// Downloads whose folder is being checked; one that fails or loses its page meanwhile is taken out.
    var decidingDownloads: [ObjectIdentifier: UUID] = [:]
    /// Documents, by file name, that failed because this save folder didn't answer.
    var silentFolders: [String: String] = [:]
    var pendingFileAction: PendingFileAction?
    var pendingMediaFetch: PendingMediaFetch?
    /// Photo and video downloads run one at a time: only one viewer can be open on the page.
    var mediaChain: Task<URL?, Never>?
    var mediaFetches: [String: Task<URL?, Never>] = [:]
    /// Cached files another app or a drag may still be reading (`MediaCache.folderName`).
    var handedOutMedia: Set<String> = []
    /// Files being copied or waiting for the Save As panel, with the number of such actions.
    var mediaInUse: [String: Int] = [:]
    var mediaDiscard: Task<Void, Never>?
    var demoMediaBytes: Int64 = 48_300_000
    let documentFetches = SerialFetches<URL?>()
    var contentProcessRecovery = ContentProcessRecovery()
    private var memoryWatcher: MemoryPressureWatcher?
    private var connectivityWatcher: ConnectivityWatcher?
    private var reconnectPolicy = ReconnectPolicy()
    private(set) lazy var voice = makeVoicePlayer()
    private(set) lazy var recorder = makeVoiceRecorder()

    init(state: AppState) {
        self.state = state
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var isVisible = false {
        didSet {
            putPageInWindow() // a trim may be holding it
            evaluateTrim()
            if isVisible && !oldValue {
                state.popoverOpens += 1
                Task { await state.refreshSaveFolder() }
                autoOpened = skipAutoOpen
                skipAutoOpen = false
                ensureChatOpen()
            }
            if isVisible != oldValue { setPageActive(isVisible) }
            if !isVisible {
                state.applyTyping([:])
                voice.pause() // no control for it while the popover is closed
                Task { await recorder.pause() } // the microphone never listens behind a closed popover
                discardOpenedMediaSoon()
            } else {
                mediaDiscard?.cancel()
            }
            if isVisible && !oldValue {
                // Opening the popover proves the user is here, whatever notifications were missed.
                pausePolicy.userIsPresent()
                evaluatePause()
            }
        }
    }

    /// Tells WhatsApp Web the page has focus while the popover is open, so the open chat counts as read.
    private func setPageActive(_ on: Bool) {
        // While locked the open chat must not count as read.
        let on = on && state.accessPolicy.allowsChatActions && !holdsPageInactive
        webView?.callAsyncJavaScript("return window.__bellcote && window.__bellcote.setActive(on);",
                                     arguments: ["on": on], in: nil, in: .page, completionHandler: nil)
    }
    /// Set while the popover is open only for a banner reply and another chat may still be on the page: that
    /// chat must not count as read.
    var holdsPageInactive = false {
        didSet { if holdsPageInactive != oldValue { setPageActive(isVisible) } }
    }
    private var autoOpened = false
    private var skipAutoOpen = false

    func skipNextAutoOpen() { skipAutoOpen = true }

    /// nil while the page is paused (`isPaused`) and in demo mode.
    private(set) var webView: WKWebView?
    private var titleObservation: NSKeyValueObservation?
    private var progressObservation: NSKeyValueObservation?
    #if DEBUG
    private var devEval: DevEval?
    /// Demo mode (`-DemoMode YES`): fixed sample data and no web view at all.
    private(set) var demo: DemoSession?
    #endif
    private nonisolated static let home = URL(string: "https://web.whatsapp.com")!

    /// WhatsApp Web rejects browsers it doesn't recognize, and a bare WKWebView has no "Safari" in its
    /// user agent. WebKit writes the rest ("Mozilla/5.0 (Macintosh; …) AppleWebKit/605.1.15 (KHTML, like
    /// Gecko)"); this adds the Safari part for the Safari that ships with this macOS, so the agent stays
    /// current as macOS updates instead of aging as a fixed string.
    nonisolated static func applicationNameForUserAgent(os: OperatingSystemVersion) -> String {
        "Version/\(safariVersion(os: os)) Safari/605.1.15"
    }

    /// Since macOS 26, Safari's version matches macOS's (macOS 26.1 ships Safari 26.1).
    nonisolated static func safariVersion(os: OperatingSystemVersion) -> String {
        guard os.majorVersion >= 26 else { return "18.0" }
        return "\(os.majorVersion).\(os.minorVersion)"
    }

    override func loadView() {
        #if DEBUG
        if DemoMode.isOn {
            view = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 640))
            let demo = DemoSession(state: state, media: media)
            self.demo = demo
            demo.start()
            devEval = DevEval.startIfRequested(webView: nil)
            // After launch has set onUnreadChange, so the menu bar shows the unread chats.
            DispatchQueue.main.async { [weak self] in self?.onUnreadChange?(demo.unreadChats) }
            return
        }
        #endif
        pruneMediaCache()
        // A plain container: the web view inside it is torn down while the screen is off and rebuilt after.
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 640))
        container.autoresizesSubviews = true
        view = container

        memoryWatcher = MemoryPressureWatcher { [weak self] critical in self?.relieveMemoryPressure(critical: critical) }
        connectivityWatcher = ConnectivityWatcher { [weak self] in self?.retryAfterReconnect() }
        awayWatcher = AwayWatcher(onChange: { [weak self] signal, on in
            guard let self else { return }
            self.pausePolicy.set(signal, on, now: .now)
            self.evaluatePause()
        }, onSystemWillSleep: { [weak self] in
            // The wake handler re-evaluates with the grace period restarted.
            self?.pausePolicy.systemWillSleep()
            self?.pauseTimer?.invalidate()
            self?.pauseTimer = nil
        }, onSystemWake: { [weak self] in
            guard let self else { return }
            self.pausePolicy.systemDidWake(now: .now)
            self.evaluatePause()
        })
        observePauseSetting()
        makeWebView()
    }

    /// While the popover is closed WebKit slows the page down and frees its memory, but keeps it running.
    /// The default would suspend it after 8 minutes, and messages would wait until something wakes it.
    static func pageConfiguration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent =
            Self.applicationNameForUserAgent(os: ProcessInfo.processInfo.operatingSystemVersion)
        config.mediaTypesRequiringUserActionForPlayback = [] // so the notification sound plays while the popover is closed
        config.preferences.inactiveSchedulingPolicy = .throttle
        return config
    }

    /// WhatsApp's own title, from the bridge (`PageTitle`) or, if it goes around that, from the web view.
    private var pageTitle = ""

    private func titleChanged(_ title: String) {
        pageTitle = title
        let count = Self.unreadCount(from: title)
        guard resumeGate.admit(.unreadTitle(count)) else { return }
        onUnreadChange?(count)
    }

    /// Builds the web view inside `view` and loads WhatsApp Web. The session lives in the default data
    /// store, so a rebuilt page signs in without a QR.
    private func makeWebView() {
        let config = Self.pageConfiguration()
        let content = WKUserContentController()
        Self.installUserScripts(in: content, startQuiet: resumeGate.isClosed)
        content.add(WeakHandler(self), name: "bellcote")
        config.userContentController = content

        let webView = QuietWebView(frame: view.bounds, configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.navigationDelegate = self
        webView.uiDelegate = self
        #if DEBUG
        webView.isInspectable = true
        #endif

        pageTitle = ""
        titleObservation = webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
            let title = wv.title ?? ""
            DispatchQueue.main.async { self?.titleChanged(title) }
        }

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            let fraction = wv.estimatedProgress
            DispatchQueue.main.async { self?.state.loading.pageProgress(fraction) }
        }

        view.addSubview(webView)
        self.webView = webView
        updateRetryTimer()
        updatePageZoom()
        state.loading.begin()
        loadHome(in: webView)

        #if DEBUG
        if let devEval { devEval.webView = webView } else { devEval = DevEval.startIfRequested(webView: webView) }
        #endif
        updateNeedsWindow()
    }

    // MARK: - Screen-off pause

    /// A page still starting up needs its window on screen, or WebKit holds it back as hidden. Once the
    /// chat list is in (or the QR shows, which the user opens the popover for) it runs fine off screen.
    nonisolated static func needsOnScreenWindow(hasPage: Bool, resuming: Bool, loggedIn: Bool,
                                                hasChats: Bool, showsQR: Bool) -> Bool {
        guard hasPage, !showsQR else { return false }
        return resuming || !(loggedIn && hasChats)
    }

    private(set) var needsWindow = false

    private func updateNeedsWindow() {
        #if DEBUG
        if demo != nil { return }
        #endif
        let needs = Self.needsOnScreenWindow(hasPage: webView != nil, resuming: resumeGate.isClosed,
                                             loggedIn: state.loggedIn, hasChats: !state.chats.isEmpty,
                                             showsQR: state.showsQR)
        guard needs != needsWindow else { return }
        needsWindow = needs
        evaluateTrim()
        log.notice("page window hold: \(needs, privacy: .public)")
        onNeedsWindowChange?(needs)
    }

    /// True between `pausePage()` and `resumePage()`: there is no web view and no WebContent process.
    private(set) var isPaused = false
    private var sendsInFlight = 0
    private var lastSend: Task<Void, Never>?
    /// Messages a reaction is on its way to.
    private var reacting = Set<String>()
    private var pausePolicy = PagePausePolicy()
    private var awayWatcher: AwayWatcher?
    private var pauseTimer: Timer?
    private var gateTimer: Timer?
    /// Closed while a rebuilt page signs back in: hides the dip and keeps missed messages silent.
    private var resumeGate = ResumeGate()

    /// Something the page is doing for the user right now; pausing waits for it. Only fields that are
    /// reset when the work ends count (`mediaChain` and the fetch queue's tail keep their last task).
    var hasWorkInFlight: Bool {
        !mediaFetches.isEmpty || pendingFileAction != nil || pendingMediaFetch != nil
            || !downloadTargets.isEmpty || !decidingDownloads.isEmpty || !documentFetches.isIdle || state.loggingOut || sendsInFlight > 0
            || media.upload.isSending || recorder.isActive
    }

    /// Tears the page down so its WebContent process exits. The chat list, login state and menu bar keep
    /// their last values until the page is back.
    func pausePage() {
        guard !isPaused, let webView else { return }
        tearDown(webView)
        isPaused = true
        updateNeedsWindow()
        log.notice("pause: page torn down")
    }

    /// Lets go of the web view and leaves its page, so its WebContent process exits.
    private func tearDown(_ webView: WKWebView) {
        titleObservation?.invalidate()
        titleObservation = nil
        progressObservation?.invalidate()
        progressObservation = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "bellcote")
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        let pendingSend = media.pendingSend // a confirmation card waiting for the user survives
        media.pendingSend = nil // so the reset doesn't delete its pasted images
        resetMediaForNewPage()
        media.pendingSend = pendingSend
        webView.load(URLRequest(url: URL(string: "about:blank")!))
        webView.removeFromSuperview()
        self.webView = nil
        pageCameUp = false
        signedInOnPage = false
    }

    /// Pauses or resumes as the policy says; while away and not yet paused, checks again when the grace
    /// period ends, or every 10 s while something is still in flight.
    private func evaluatePause() {
        pauseTimer?.invalidate()
        pauseTimer = nil
        let enabled = state.pausesWhenAway
        if pausePolicy.shouldResume(enabled: enabled) {
            resumePage()
            return
        }
        if pausePolicy.shouldPause(now: .now, enabled: enabled, loggedIn: state.loggedIn && !state.showsQR,
                                   busy: hasWorkInFlight) {
            pausePage()
            pausePolicy.didPause()
            return
        }
        guard enabled, !pausePolicy.isPaused, !pausePolicy.isSystemAsleep,
              let since = pausePolicy.awaySince else { return }
        let due = max(since.addingTimeInterval(PagePausePolicy.grace), Date.now.addingTimeInterval(10))
        pauseTimer = Timer.scheduledTimer(withTimeInterval: due.timeIntervalSinceNow, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluatePause() }
        }
    }

    private var trimPolicy = PageTrimPolicy()
    private var trimTimer: Timer?
    private var trimming = false

    /// Nobody is looking at the page, and it isn't loading.
    private var canTrim: Bool {
        webView != nil && pageCameUp && !needsWindow && !isVisible
    }

    /// Has WebKit free again what the running page can rebuild (`PageTrimPolicy`). The page stays signed in
    /// and alerts keep arriving.
    private func evaluateTrim() {
        trimTimer?.invalidate()
        trimTimer = nil
        guard !trimming else { return } // it calls back when done
        trimPolicy.setIdle(canTrim, now: .now)
        if trimPolicy.shouldTrim(now: .now, busy: hasWorkInFlight), let webView {
            trim(webView)
            return
        }
        guard let next = trimPolicy.nextCheck(now: .now) else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: next.timeIntervalSinceNow, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluateTrim() }
        }
        timer.tolerance = 5
        trimTimer = timer
    }

    /// WebKit frees a throttled page's memory once each time the page enters a window, and a closed popover
    /// is ordered out without the page leaving it. So the page leaves for a moment and comes back; WebKit
    /// reports each change on a later turn of the run loop, hence the wait.
    private func trim(_ webView: WKWebView) {
        trimming = true
        webView.removeFromSuperview()
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard let self else { return }
            self.putPageInWindow()
            self.trimming = false
            self.trimPolicy.didTrim(now: .now)
            log.notice("trim: page re-entered its window")
            self.evaluateTrim()
        }
    }

    private func putPageInWindow() {
        guard let webView, webView.superview == nil else { return }
        webView.frame = view.bounds
        view.addSubview(webView)
    }

    /// The setting applies at once: turning it off brings a paused page back.
    private func observePauseSetting() {
        withObservationTracking {
            _ = state.pausesWhenAway
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                self?.evaluatePause()
                self?.observePauseSetting()
            }
        }
    }

    /// Rebuilds the page in the background after `pausePage()`.
    func resumePage() {
        pausePolicy.didResume() // Retry and Log Out resume directly; keep the policy in step
        guard isPaused else { return }
        isPaused = false
        resumeGate.close(at: .now)
        state.resuming = true
        armGateTimer(after: ResumeGate.timeout)
        makeWebView()
        log.notice("pause: page rebuilt")
    }

    /// Opens the gate once its timeout has passed; checks again until then (a clock change can make
    /// the first check early).
    private func armGateTimer(after delay: TimeInterval) {
        gateTimer?.invalidate()
        gateTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.resumeGate.isClosed else { return }
                guard self.resumeGate.expire(now: .now) else { self.armGateTimer(after: 10); return }
                log.notice("pause: chat list didn't come back in time; alerts are on again")
                self.gateOpened()
                self.updateNeedsWindow()
            }
        }
    }

    /// The rebuilt page is back (or gave up waiting): alerts and the chime are on again, and the title
    /// count dropped meanwhile is applied, since title KVO fires only on a change.
    private func gateOpened() {
        gateTimer?.invalidate()
        gateTimer = nil
        state.resuming = false
        if let content = webView?.configuration.userContentController {
            Self.installUserScripts(in: content, startQuiet: false)
        }
        webView?.callAsyncJavaScript("return window.__bellcote && window.__bellcote.setQuiet(false);",
                                     arguments: [:], in: nil, in: .page, completionHandler: nil)
        if webView != nil { onUnreadChange?(Self.unreadCount(from: pageTitle)) }
    }

    /// Runs before the bridge on a rebuilt page, so it starts without WhatsApp's chime.
    nonisolated static let startQuietScript = "window.__wbStartQuiet = true;"

    /// The document-start scripts, in order. User scripts run again on every load of the same web view,
    /// so the quiet script is dropped once the gate opens (`gateOpened`), or a later reload would stay mute.
    nonisolated static func userScriptSources(startQuiet: Bool) -> [String] {
        (startQuiet ? [startQuietScript] : []) + [PageLanguage.script(), PageTitle.script, Bridge.script, BridgeMedia.script]
    }

    private static func installUserScripts(in content: WKUserContentController, startQuiet: Bool) {
        content.removeAllUserScripts()
        for source in userScriptSources(startQuiet: startQuiet) {
            content.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart,
                                               forMainFrameOnly: true))
        }
    }

    // MARK: - Public actions

    func focus() {
        // While locked nothing behind the lock card may take keyboard focus.
        guard state.accessPolicy.allowsChatActions else { return }
        if state.loggedIn {
            state.focusRequest += 1
        } else {
            view.window?.makeFirstResponder(webView)
        }
    }

    enum SendResult: Equatable {
        case ok
        /// A picked @mention wasn't in WhatsApp's member list, so nothing was sent.
        case mentionNotFound
        case failed
    }

    /// `mentions` are the member names picked in the composer; each "@Name" in `text` is sent as a real mention.
    /// With `key`, the text goes only to the chat with that ID, not to another one of the same name.
    func send(_ text: String, to title: String, key: String? = nil, replyTo: String? = nil, mentions: [String] = [],
              completion: @escaping (SendResult) -> Void) {
        guard state.accessPolicy.allowsChatActions else { completion(.failed); return }
        // One Unicode form on both sides: JavaScript compares code units, so a decomposed "s" plus cedilla
        // in pasted text would not match a picked "\u{015F}" and the mention would go out as plain text.
        let text = text.precomposedStringWithCanonicalMapping
        let mentions = mentions.map(\.precomposedStringWithCanonicalMapping)
        #if DEBUG
        if let demo {
            completion(demo.send(text, to: title, replyTo: replyTo) ? .ok : .failed)
            state.focusRequest += 1
            return
        }
        #endif
        // WhatsApp Web accepts text only while the page has keyboard focus. Focus stays on the web view only
        // while the text is inserted, then returns to the compose box (the send click needs no focus), so
        // nothing typed meanwhile leaks into the hidden page.
        sendsInFlight += 1
        let previous = lastSend // one at a time: all of them use the page's one compose box
        lastSend = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            defer { self.sendsInFlight -= 1 }
            let outcome = await self.sendSteps(text, to: title, key: key, replyTo: replyTo, mentions: mentions)
            log.notice("send: \(outcome, privacy: .public)")
            self.state.focusRequest += 1
            completion(outcome == "ok" ? .ok : outcome == "mention-not-found" ? .mentionNotFound : .failed)
        }
    }

    var isSendingText: Bool { sendsInFlight > 0 }

    private func sendSteps(_ text: String, to title: String, key: String?, replyTo: String?, mentions: [String]) async -> String {
        await closeLeftoverRecorder()
        if let replyTo {
            let quoted = await runJS(
                "return window.__wbMedia ? await window.__wbMedia.reply(title, id) : 'no-bridge';",
                ["title": title, "id": replyTo])
            guard quoted == "ok" else {
                await clearReply()
                return "reply: \(quoted)"
            }
        } else {
            // A leftover quote (late, or impossible to close) must not turn a plain message into a reply.
            let cleared = await runJS(
                "return window.__wbMedia ? await window.__wbMedia.clearReply() : 'ok';", [:])
            guard cleared == "ok" else { return "stale-quote: \(cleared)" }
        }
        view.window?.makeFirstResponder(webView)
        let inserted = await runJS(
            "return window.__bellcote ? await window.__bellcote.insert(title, text, mentions, key) : 'no-bridge';",
            ["title": title, "text": text, "mentions": mentions, "key": key ?? ""])
        state.focusRequest += 1
        guard inserted == "inserted" else {
            if replyTo != nil { await clearReply() }
            return inserted
        }
        let submitted = await runJS(
            "return window.__bellcote ? await window.__bellcote.submit(title, key) : 'no-bridge';",
            ["title": title, "key": key ?? ""])
        if submitted != "ok", replyTo != nil { await clearReply() }
        return submitted
    }

    /// Adds your reaction to a message of the open chat, or takes it back if it is the one you already gave.
    func react(_ emoji: String, to msg: ChatMessage) {
        guard state.accessPolicy.allowsChatActions, msg.canReact, let chat = state.current else { return }
        // Its result shares the status pill with an upload, and the upload has the page.
        guard !media.upload.isSending else { NSSound.beep(); return }
        #if DEBUG
        if let demo { demo.react(emoji, to: msg.id, in: chat); return }
        #endif
        // The same emoji twice takes the reaction back, so an impatient second click must not count.
        guard reacting.insert(msg.id).inserted else { return }
        sendsInFlight += 1
        let previous = lastSend // opens WhatsApp's own menus, so never during a send
        lastSend = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            defer {
                self.sendsInFlight -= 1
                self.reacting.remove(msg.id)
            }
            let outcome = await self.runJS(
                "return window.__wbMedia ? await window.__wbMedia.react(title, id, emoji) : 'no-bridge';",
                ["title": chat, "id": msg.id, "emoji": emoji])
            log.notice("react: \(outcome, privacy: .public)")
            guard outcome != "ok", outcome != "unchanged" else { return }
            NSSound.beep()
            guard !self.media.upload.isSending else { return }
            self.media.upload = .failed(String(localized: "Couldn't react to the message"))
        }
    }

    /// Members of the open group matching `query`, from WhatsApp Web's own @ list (at most 8).
    /// nil when the lookup was skipped (a newer one or a send came first): keep what is shown.
    func mentionCandidates(_ query: String, in title: String) async -> [String]? {
        #if DEBUG
        if let demo { return demo.mentionCandidates(query, in: title) }
        #endif
        guard let webView else { return [] }
        return await withCheckedContinuation { continuation in
            webView.callAsyncJavaScript(
                "return window.__bellcote ? await window.__bellcote.mentionCandidates(title, query) : [];",
                arguments: ["title": title, "query": query], in: nil, in: .page) { result in
                if case .success(let value) = result, let names = value as? [String] {
                    // WhatsApp filters too, but its list can lag one keystroke behind.
                    continuation.resume(returning: names.filter { Mentions.matches($0, query: query) })
                } else if case .success = result {
                    continuation.resume(returning: nil)
                } else {
                    continuation.resume(returning: [])
                }
            }
        }
    }

    @discardableResult
    func clearReply() async -> Bool {
        let outcome = await runJS(
            "return window.__wbMedia ? await window.__wbMedia.clearReply() : 'ok';", [:])
        if outcome != "ok" { log.error("clearReply: \(outcome, privacy: .public)") }
        return outcome == "ok"
    }

    private func runJS(_ source: String, _ arguments: [String: Any]) async -> String {
        guard let webView else { return "no-bridge" }
        return await withCheckedContinuation { continuation in
            webView.callAsyncJavaScript(source, arguments: arguments, in: nil, in: .page) { result in
                if case .success(let value) = result, let s = value as? String {
                    continuation.resume(returning: s)
                } else {
                    continuation.resume(returning: "error")
                }
            }
        }
    }

    /// Set when the access policy held back the first load of WhatsApp Web; `accessChanged` does it later.
    private var homeHeldBack = false
    /// When the page was last loaded again because it came in another language (see `checkPageLanguage`).
    private var lastLanguageRetry: Date?
    /// WhatsApp's local data is being deleted, so its page must stay closed.
    private var clearingSession = false

    /// Every load of WhatsApp Web goes through here, so nothing is fetched while the access policy says no.
    private func loadHome(in webView: WKWebView) {
        // Every new or reloaded page starts with the current policy's sound setting, including a launch
        // that is already locked and a page rebuilt after a screen-lock pause.
        webView.setAllMediaPlaybackSuspended(!state.accessPolicy.deliversAlerts, completionHandler: nil)
        guard state.accessPolicy.loadsWhatsApp else { homeHeldBack = true; return }
        homeHeldBack = false
        PageLanguage.apply(to: webView.configuration.websiteDataStore.httpCookieStore) { [weak self, weak webView] in
            guard let self, let webView, webView === self.webView, !self.homeHeldBack,
                  !self.clearingSession else { return }
            // The policy may have changed while the cookie was being set.
            guard self.state.accessPolicy.loadsWhatsApp else { self.homeHeldBack = true; return }
            webView.load(PageLanguage.request(for: Self.home))
        }
    }

    /// Called when the access state changes; loads WhatsApp Web if it was held back and may load now.
    func accessChanged(_ policy: AccessPolicy) {
        if !policy.allowsChatActions {
            // Nothing half-done may be confirmed with a key press behind the lock card.
            state.lockDown()
            media.cancelPendingSend()
            media.pendingLink = nil
            voice.stop()
            Task { await recorder.cancel() }
        }
        setPageActive(isVisible)
        // The page's own sounds count as alerts.
        webView?.setAllMediaPlaybackSuspended(!policy.deliversAlerts, completionHandler: nil)
        guard policy.loadsWhatsApp, homeHeldBack, let webView else { return }
        state.loading.begin()
        loadHome(in: webView)
    }

    /// The current page showed the chat list or the QR code, so WhatsApp's scripts are running.
    private var pageCameUp = false {
        didSet {
            if pageCameUp { reconnectPolicy.pageCameUp() } else { trimPolicy.pageReplaced() }
            updateRetryTimer()
            evaluateTrim()
        }
    }

    /// Runs only while there is a page that hasn't come up yet.
    private var retryTimer: Timer?

    private func updateRetryTimer() {
        guard webView != nil, !pageCameUp else {
            retryTimer?.invalidate()
            retryTimer = nil
            return
        }
        guard retryTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.retryIfStalled() }
        }
        timer.tolerance = 1
        retryTimer = timer
    }

    /// The network may only be slow, so nothing reports that it is back: try again with growing pauses.
    private func retryIfStalled() {
        let mayRestart = !isPaused && !homeHeldBack && !clearingSession && !state.loggingOut && !state.showsQR
            && !signedInOnPage && state.loading.mayRestart()
        guard reconnectPolicy.shouldRetry(stalled: mayRestart, online: connectivityWatcher?.isOnline ?? true,
                                          now: .now) else { return }
        log.notice("stalled: automatic retry \(self.reconnectPolicy.retries, privacy: .public)")
        reload()
    }

    /// The current page showed the signed-in screen, even with an empty chat list. WhatsApp runs then and
    /// reconnects by itself, so an automatic retry would only disturb it.
    private var signedInOnPage = false

    nonisolated static func showsSignedIn(_ dict: [String: Any]) -> Bool {
        switch gateEvent(dict) {
        case .state(let loggedIn, _), .login(let loggedIn, _): return loggedIn
        default: return false
        }
    }

    /// Whether a bridge message proves that WhatsApp Web started.
    nonisolated static func showsPageCameUp(_ dict: [String: Any]) -> Bool {
        switch gateEvent(dict) {
        case .state(let loggedIn, let chatCount): return loggedIn && chatCount > 0
        case .login(_, let qr): return qr
        default: return false
        }
    }

    func reload() {
        #if DEBUG
        if demo != nil { return }
        #endif
        // Retry while paused (or any reload then) brings the page back instead.
        guard let webView else { resumePage(); return }
        guard !clearingSession else { return } // it loads the page itself when done
        state.resetHealth()
        // On a dropping network WebKit keeps the scripts that broke off as failed in the WebContent process's
        // memory cache, and hands those failures to every later load in that process, even one that ignores
        // the cache. WhatsApp Web then never starts (measured 2026-12), so a page that didn't come up gets a
        // new web view and process. The session is in the data store and stays.
        guard pageCameUp else {
            log.notice("reload: the page never came up, rebuilding the web view")
            tearDown(webView)
            makeWebView()
            return
        }
        pageCameUp = false
        signedInOnPage = false
        state.loading.begin()
        // Not `webView.reload()`: that can repeat a request WhatsApp made itself, without our language.
        loadHome(in: webView)
    }

    // MARK: - Page zoom

    /// The sign-in and startup screens need a layout about 580 px wide (measured live 2026-11) and would be
    /// cut off at the popover's 420 pt, so they are zoomed out. The chat screen keeps 1: the compact layout
    /// is made for 420.
    nonisolated static func pageZoom(loggedIn: Bool, width: CGFloat = PopoverHeight.width) -> CGFloat {
        loggedIn ? 1 : min(1, width / signInLayoutWidth)
    }
    nonisolated static let signInLayoutWidth: CGFloat = 600

    private func updatePageZoom() {
        guard let webView else { return }
        let zoom = Self.pageZoom(loggedIn: state.loggedIn)
        if webView.pageZoom != zoom { webView.pageZoom = zoom }
    }

    // MARK: - Log out

    enum LogOutOutcome: Equatable {
        /// WhatsApp Web logged out itself, so the phone's linked device list drops this Mac.
        case signedOut
        /// WhatsApp's own logout didn't finish; only the local session was deleted. The phone still lists
        /// the device until the user removes it there.
        case clearedLocally
    }

    /// Logs out through WhatsApp Web's own menu first, then waits for the QR screen. If that fails, it deletes
    /// web.whatsapp.com's local data and loads the page again, which also ends on the QR screen.
    func logOut() async -> LogOutOutcome {
        if isPaused {
            // The logout click needs the page; bring it back and wait for the chat screen first.
            resumePage()
            // The kept chat list is stale, so only the gate says the page is back (at most its timeout).
            let deadline = Date().addingTimeInterval(ResumeGate.timeout + 5)
            while Date() < deadline && resumeGate.isClosed && !state.showsQR {
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        let clicked = await runJS(
            "return window.__bellcote ? await window.__bellcote.logOut() : 'no-bridge';", [:])
        log.notice("logOut: \(clicked, privacy: .public)")
        var outcome = LogOutOutcome.clearedLocally
        // "no-confirm": the item was clicked but no dialog button was found; WhatsApp may not ask.
        // "error": the page went away mid-call, which WhatsApp's own logout also does when it reloads.
        if ["ok", "no-confirm", "error"].contains(clicked), await waitForSignedOut(timeout: 30) {
            outcome = .signedOut
        } else {
            await clearLocalSession()
        }
        UserDefaults.standard.removeObject(forKey: "lastChat")
        voice.stop()
        clearMediaCache()
        return outcome
    }

    private func waitForSignedOut(timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !state.loggedIn && state.showsQR { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    /// Leaves the page first so WhatsApp's IndexedDB and service worker are closed, then removes only
    /// WhatsApp's records. The WebCrypto keychain key stays: a new session writes new data with it.
    private func clearLocalSession() async {
        guard let webView else { return }
        clearingSession = true
        defer { clearingSession = false }
        webView.load(URLRequest(url: URL(string: "about:blank")!))
        for _ in 0..<40 where webView.isLoading || webView.url?.absoluteString != "about:blank" {
            try? await Task.sleep(for: .milliseconds(100))
        }
        let store = webView.configuration.websiteDataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: types)
        let whatsApp = records.filter { $0.displayName.lowercased().contains("whatsapp") }
        await store.removeData(ofTypes: types, for: whatsApp)
        clearingSession = false
        state.setLoggedIn(false)
        updatePageZoom()
        state.resetHealth()
        state.loading.begin()
        loadHome(in: webView)
    }

    /// × was pressed while the chat was still opening.
    private var closesAfterOpening: UUID?

    func openChat(_ chat: ChatSummary, completion: ((Bool) -> Void)? = nil) {
        openChat(title: chat.title, key: chat.jid, completion: completion)
    }

    func openChat(title: String, key: String = "", completion: ((Bool) -> Void)? = nil) {
        // Also stops the automatic open of the last chat when the popover opens while locked.
        guard state.accessPolicy.allowsChatActions else { completion?(false); return }
        #if DEBUG
        if let demo {
            voice.stop()
            if dropRecording(unlessFor: title, key: key) { demo.stopRecording() }
            let ok = demo.open(title: title, key: key)
            if ok { state.chatClosed = false; focus() } else if completion == nil { NSSound.beep() }
            completion?(ok)
            return
        }
        #endif
        guard let webView else { completion?(false); return }
        // The strip moves now, not when WhatsApp Web has opened the chat (0.1 to 0.2 s later).
        let opening = state.beginOpening(title: title, key: key)
        closesAfterOpening = nil
        // The page can hang: then `current` decides again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak state] in state?.finishOpening(opening, ok: false) }
        webView.callAsyncJavaScript(
            """
            if (drop && window.__wbMedia) await window.__wbMedia.voiceCancel();
            return window.__bellcote ? await window.__bellcote.openKey(key, title) : 'no-bridge';
            """,
            arguments: ["title": title, "key": key, "drop": dropRecording(unlessFor: title, key: key)], in: nil, in: .page
        ) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let ok: Bool
                if case .success(let value) = result, value as? String == "ok" { ok = true } else { ok = false }
                self.state.finishOpening(opening, ok: ok)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.state.loosenOpening(opening) }
                if self.closesAfterOpening == opening.id {
                    self.closesAfterOpening = nil
                    completion?(false)
                    if ok || self.state.current != nil { self.closeOnPage() }
                    return
                }
                if ok {
                    UserDefaults.standard.set(key.isEmpty ? title : key, forKey: "lastChat")
                    self.state.chatClosed = false
                    self.focus()
                } else if completion == nil {
                    NSSound.beep()
                }
                completion?(ok)
            }
        }
    }

    /// Closes the open chat on the page. The popover then shows no chat, and opening it again doesn't
    /// bring the last chat back until the user picks one.
    func closeChat() {
        guard state.current != nil || state.opening != nil, state.accessPolicy.allowsChatActions else { return }
        #if DEBUG
        if let demo {
            voice.stop()
            if dropRecording(unlessFor: "", key: "") { demo.stopRecording() }
            demo.close()
            state.chatClosed = true
            return
        }
        #endif
        // Still opening: the page can only close it once it is open.
        if let opening = state.opening {
            state.cancelOpening()
            closesAfterOpening = opening.id
            return
        }
        closeOnPage()
    }

    private func closeOnPage() {
        guard let webView else { return }
        // Set before the page closes the chat: a list update with no open chat can arrive before this
        // call returns, and ensureChatOpen must not reopen the chat that is being closed.
        state.chatClosed = true
        webView.callAsyncJavaScript(
            """
            if (drop && window.__wbMedia) await window.__wbMedia.voiceCancel();
            return window.__bellcote ? await window.__bellcote.closeChat() : false;
            """,
            arguments: ["drop": dropRecording(unlessFor: "", key: "")], in: nil, in: .page
        ) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                if case .success(let value) = result, value as? Bool == true {
                    self.voice.stop()
                } else {
                    if self.state.current != nil { self.state.chatClosed = false }
                    NSSound.beep()
                }
            }
        }
    }

    // MARK: - Search

    /// The query is passed as an argument, not embedded in the script. Focus wasn't needed in live tests,
    /// so the first responder is left alone. A newer search or `clearSearch()` yields "superseded".
    func search(_ query: String) async -> SearchResponse {
        #if DEBUG
        if let demo { return demo.search(query) }
        #endif
        guard let webView else { return SearchResponse(status: "no-bridge", results: []) }
        return await withCheckedContinuation { continuation in
            webView.callAsyncJavaScript(
                "return window.__bellcote ? await window.__bellcote.search(query) : {status: 'no-bridge', results: []};",
                arguments: ["query": query], in: nil, in: .page
            ) { result in
                let response: SearchResponse
                switch result {
                case .success(let value): response = SearchResponse.parse(value)
                case .failure: response = SearchResponse(status: "error", results: [])
                }
                if response.status != "ok" { log.notice("search: \(response.status, privacy: .public)") }
                continuation.resume(returning: response)
            }
        }
    }

    func openSearchResult(_ title: String, completion: @escaping (Bool) -> Void) {
        #if DEBUG
        if demo != nil { openChat(title: title, completion: completion); return }
        #endif
        guard let webView else { completion(false); return }
        state.cancelOpening() // this one is the last pick now
        closesAfterOpening = nil
        webView.callAsyncJavaScript(
            """
            if (drop && window.__wbMedia) await window.__wbMedia.voiceCancel();
            return window.__bellcote ? await window.__bellcote.openSearchResult(title) : 'no-bridge';
            """,
            arguments: ["title": title, "drop": dropRecording(unlessFor: title, key: nil)], in: nil, in: .page
        ) { result in
            var outcome = "error"
            if case .success(let value) = result, let s = value as? String { outcome = s }
            log.notice("openSearchResult: \(outcome, privacy: .public)")
            DispatchQueue.main.async { [weak self] in
                if outcome == "ok" { self?.state.chatClosed = false }
                completion(outcome == "ok")
            }
        }
    }

    func loadOlder(completion: @escaping (OlderLoadResult) -> Void) {
        #if DEBUG
        if demo != nil { completion(.reachedStart(phoneOnly: false)); return }
        #endif
        guard let webView else { completion(.failed); return }
        webView.callAsyncJavaScript(
            "return window.__bellcote ? await window.__bellcote.loadOlder() : null;",
            arguments: [:], in: nil, in: .page
        ) { result in
            let outcome: OlderLoadResult
            if case .success(let value) = result { outcome = OlderLoadResult(value) } else { outcome = .failed }
            log.notice("loadOlder: \(String(describing: outcome), privacy: .public)")
            DispatchQueue.main.async { completion(outcome) }
        }
    }

    /// Shows more of a long message that WhatsApp Web cut: the next part, or all of it. The list updates
    /// through the usual messages update. Returns the text shown now, nil if it couldn't be loaded.
    func readMore(_ msg: ChatMessage, all: Bool = false) async -> String? {
        #if DEBUG
        if let demo { return demo.readMore(msg.id) }
        #endif
        guard let webView else { return nil }
        return await withCheckedContinuation { continuation in
            webView.callAsyncJavaScript(
                "return window.__bellcote ? await window.__bellcote.readMore(id, all) : null;",
                arguments: ["id": msg.id, "all": all], in: nil, in: .page
            ) { result in
                let reply = (try? result.get()) as? [String: Any]
                let status = reply?["status"] as? String ?? "error"
                if status != "ok" { log.notice("readMore: \(status, privacy: .public)") }
                continuation.resume(returning: status == "ok" ? reply?["text"] as? String : nil)
            }
        }
    }

    func clearSearch() {
        webView?.callAsyncJavaScript("return window.__bellcote ? await window.__bellcote.clearSearch() : false;",
                                     arguments: [:], in: nil, in: .page, completionHandler: nil)
    }

    private func ensureChatOpen() {
        guard isVisible, !autoOpened, state.loggedIn, !state.searchActive, !state.chatClosed,
              state.current == nil, !state.chats.isEmpty else { return }
        autoOpened = true
        // "lastChat" holds an ID; a title from older versions is accepted too.
        let last = UserDefaults.standard.string(forKey: "lastChat")
        let target = state.chats.first(where: { $0.key == last })
            ?? state.chats.first(where: { $0.title == last })
            ?? state.chats.first(where: { !$0.pinned })
            ?? state.chats.first
        if let target = target { openChat(target) }
    }

    // MARK: - JS → Swift

    /// Accepts bridge messages only from WhatsApp's main frame over HTTPS. The bridge scripts are injected
    /// into the main frame only, so no other page or iframe can post fake state through
    /// `window.webkit.messageHandlers.bellcote`.
    nonisolated static func isTrustedBridgeSender(isMainFrame: Bool, scheme: String, host: String) -> Bool {
        isMainFrame && scheme.lowercased() == "https" && host.lowercased() == home.host
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        let origin = message.frameInfo.securityOrigin
        guard Self.isTrustedBridgeSender(isMainFrame: message.frameInfo.isMainFrame,
                                         scheme: origin.protocol, host: origin.host) else {
            log.notice("bridge message rejected: \(origin.protocol, privacy: .public)://\(origin.host, privacy: .public)")
            return
        }
        guard let dict = message.body as? [String: Any] else { return }
        if Self.showsPageCameUp(dict) { pageCameUp = true }
        if Self.showsSignedIn(dict) { signedInOnPage = true }
        if let event = Self.gateEvent(dict) {
            let admitted = resumeGate.admit(event)
            if resumeGate.openedOnLastAdmit { gateOpened() }
            if !admitted {
                updateNeedsWindow()
                return
            }
        }
        defer { updateNeedsWindow() }
        if dict["type"] as? String == "state" {
            handleState(dict)
            return
        }
        if dict["type"] as? String == "login" {
            state.setLoggedIn(dict["loggedIn"] as? Bool ?? false)
            updatePageZoom()
            let qr = dict["qr"] as? Bool ?? false
            if state.showsQR != qr {
                state.setShowsQR(qr)
                if qr {
                    clearMediaCache()
                    UserDefaults.standard.removeObject(forKey: "lastChat")
                }
            }
            return
        }
        if dict["type"] as? String == "title" {
            // Reported on the main queue like the web view's title, so the two keep their order. Kept at
            // once, because the next message may open the resume gate, which reads it.
            let title = dict["title"] as? String ?? ""
            pageTitle = title
            DispatchQueue.main.async { [weak self] in self?.titleChanged(title) }
            return
        }
        if dict["type"] as? String == "startup" {
            state.loading.startupUpdate(percent: (dict["percent"] as? NSNumber)?.intValue,
                                        text: dict["text"] as? String ?? "")
            return
        }
        if dict["type"] as? String == "messages" {
            handleMessages(dict)
            return
        }
        if dict["type"] as? String == "typing" {
            // One sent just before the popover closed can arrive after it.
            state.applyTyping(isVisible ? TypingStatus.parse(dict) : [:])
            return
        }
        if dict["type"] as? String == "voiceLevels" {
            recorder.hear((dict["levels"] as? [NSNumber] ?? []).map(\.doubleValue))
            return
        }
        if dict["type"] as? String == "voiceRecording" {
            recorder.report(dict["state"] as? String ?? "", seconds: (dict["seconds"] as? NSNumber)?.intValue ?? 0)
            return
        }
        if dict["type"] as? String == "health" {
            if let report = HealthReport(dict) { state.applyHealth(report) }
            return
        }
        if dict["type"] as? String == "thumb" {
            media.enqueueThumbnail(key: dict["key"] as? String ?? "", dataURL: dict["data"] as? String ?? "")
            return
        }
        guard dict["type"] as? String == "notify",
              let id = dict["id"] as? String else { return }
        let msg = IncomingNotification(id: id,
                                       title: dict["title"] as? String ?? "WhatsApp",
                                       body: dict["body"] as? String ?? "",
                                       tag: dict["tag"] as? String ?? "")
        onNotification?(msg)
    }

    private func handleMessages(_ dict: [String: Any]) {
        let raw = dict["items"] as? [[String: Any]] ?? []
        var seen = Set<String>()
        let items: [ChatMessage] = raw.compactMap { d in
            let base = d["id"] as? String ?? ""
            var id = base.isEmpty ? "empty" : base
            var n = 1
            while seen.contains(id) { n += 1; id = "\(base)#\(n)" }
            seen.insert(id)
            let media = d["media"] as? Bool ?? false
            return ChatMessage(id: id,
                               system: d["kind"] as? String == "system",
                               outgoing: d["out"] as? Bool ?? false,
                               text: ChatMessage.messageText(text: d["text"] as? String ?? "", media: media,
                                                             placeholder: d["placeholder"] as? String ?? ""),
                               media: media,
                               time: d["time"] as? String ?? "",
                               sender: d["sender"] as? String ?? "",
                               quote: d["quote"] as? String ?? "",
                               status: d["status"] as? String ?? "",
                               attachment: MessageMedia.parse(d),
                               day: d["day"] as? String ?? "",
                               truncated: d["more"] as? Bool ?? false,
                               reactions: MessageReactions.parse(d))
        }
        let chat = (dict["chat"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let sameChat = state.messagesChat == chat
        if state.messagesChat != chat {
            state.messagesChat = chat
            voice.stop() // its bubble, with the pause button, is gone
        }
        if state.messages != items {
            if sameChat, HapticSchedule.gainedIncoming(previous: state.messages, current: items) {
                onIncomingInOpenChat?()
            }
            state.messages = items
        }
    }

    private func handleState(_ dict: [String: Any]) {
        let raw = dict["chats"] as? [[String: Any]] ?? []
        let chats: [ChatSummary] = raw.compactMap { d in
            guard let title = d["title"] as? String, !title.isEmpty else { return nil }
            return ChatSummary(title: title,
                               avatar: d["avatar"] as? String ?? "",
                               pinned: d["pinned"] as? Bool ?? false,
                               unread: (d["unread"] as? NSNumber)?.intValue ?? 0,
                               jid: d["id"] as? String ?? "")
        }
        let current = (dict["current"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let currentID = (dict["currentId"] as? String).flatMap { $0.isEmpty ? nil : $0 }

        let loggedIn = dict["loggedIn"] as? Bool ?? false
        state.lastChatListAt = Date()
        state.chatListStalls = (dict["publishStalls"] as? NSNumber)?.intValue ?? 0
        state.applyChatList(chats, current: current, currentID: currentID, loggedIn: loggedIn,
                            listEmpty: dict["listEmpty"] as? Bool ?? false)
        updatePageZoom()
        if let key = state.currentKey { UserDefaults.standard.set(key, forKey: "lastChat") }

        if isVisible { setPageActive(true) } // a reload may have reset the JS state
        ensureChatOpen()
    }

    /// The bridge messages the resume gate decides on; other types always pass.
    nonisolated static func gateEvent(_ dict: [String: Any]) -> ResumeGate.Event? {
        switch dict["type"] as? String {
        case "state":
            return .state(loggedIn: dict["loggedIn"] as? Bool ?? false,
                          chatCount: (dict["chats"] as? [Any])?.count ?? 0)
        case "login":
            return .login(loggedIn: dict["loggedIn"] as? Bool ?? false, qr: dict["qr"] as? Bool ?? false)
        case "notify":
            return .notify
        default:
            return nil
        }
    }

    // MARK: - Links, file uploads, downloads

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.shouldPerformDownload {
            decisionHandler(.download); return
        }
        guard let url = action.request.url else { decisionHandler(.allow); return }
        // A nil target frame means a new window; treat it like the main frame.
        let decision = LinkPolicy.decision(for: url, isMainFrame: action.targetFrame?.isMainFrame ?? true,
                                           isLinkClick: action.navigationType == .linkActivated)
        switch decision {
        case .allow:
            decisionHandler(.allow)
        case .openExternally:
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        case .block:
            log.notice("navigation blocked: \(url.scheme ?? "", privacy: .public)://\(url.host ?? "", privacy: .public)")
            decisionHandler(.cancel)
        }
    }

    /// The network came back or the Mac woke: retry a load that failed or stalled meanwhile.
    private func retryAfterReconnect() {
        guard !isPaused else { return }
        // The chat list is kept through a pause or a reload, so it doesn't prove the new page signed in.
        guard reconnectPolicy.shouldReload(hasChats: pageCameUp && !resumeGate.isClosed, showsQR: state.showsQR,
                                           stalled: state.loading.isStalled(), now: .now) else { return }
        log.notice("reconnect: reloading WhatsApp Web")
        reload()
    }

    /// Lets go of caches that rebuild on their own. The session, cookies and IndexedDB are untouched,
    /// so WhatsApp stays signed in.
    private func relieveMemoryPressure(critical: Bool) {
        guard !isPaused else { return }
        log.notice("memory pressure: \(critical ? "critical" : "warning", privacy: .public)")
        webView?.configuration.websiteDataStore.removeData(ofTypes: [WKWebsiteDataTypeMemoryCache],
                                                           modifiedSince: .distantPast) {}
        URLCache.shared.removeAllCachedResponses()
        AvatarCache.removeAll()
    }

    /// WebKit's content process died (memory pressure or a WebKit crash): the page is gone, so load it again.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return } // a page torn down by the pause
        log.error("web content process terminated")
        if contentProcessRecovery.shouldReload(at: .now) {
            reload()
        } else {
            state.loading.fail()
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        state.loading.begin()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        state.loading.pageFinished()
        checkPageLanguage(webView)
    }

    /// The page came in another language after all (WhatsApp reloaded its sign-in page itself, or an old copy
    /// came from the cache): loads it again, but not over and over (`PageLanguage.mayRetry`).
    private func checkPageLanguage(_ webView: WKWebView) {
        guard webView === self.webView, webView.url?.host() == Self.home.host() else { return }
        webView.evaluateJavaScript(PageLanguage.currentLanguageScript) { [weak self, weak webView] result, _ in
            guard let self, let webView, webView === self.webView, let lang = result as? String,
                  !PageLanguage.matches(pageLang: lang), PageLanguage.mayRetry(last: self.lastLanguageRetry) else { return }
            self.lastLanguageRetry = .now
            log.notice("page language is \(lang, privacy: .public), loading again in \(PageLanguage.current, privacy: .public)")
            self.state.loading.begin()
            self.loadHome(in: webView)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        loadFailed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadFailed(error)
    }

    /// A load cancelled because a new one replaced it (WhatsApp's own redirect) isn't a failure.
    private func loadFailed(_ error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        // A response that turns into a download also "stops" the load; that isn't a connection error.
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }
        log.info("page failed to load: \(ns.domain, privacy: .public) \(ns.code, privacy: .public)")
        state.loading.fail()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        pageCameUp = false
        signedInOnPage = false
        state.resetHealth()
        resetMediaForNewPage()
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(response.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        if let cached = mediaDownloadTarget(response: response, suggestedFilename: suggestedFilename) {
            downloadTargets[ObjectIdentifier(download)] = (suggestedFilename, cached)
            completionHandler(cached)
            return
        }
        let id = ObjectIdentifier(download), mark = UUID()
        decidingDownloads[id] = mark
        Task { @MainActor in
            let answer = await state.saveFolderForSaving()
            var target: URL?
            if let folder = answer.url {
                target = await SystemCall.run { Self.uniqueURL(in: folder, name: suggestedFilename) }
            }
            // `download` is still held here, so its identifier can't belong to another one.
            let wanted = decidingDownloads[id] == mark
            if wanted { decidingDownloads[id] = nil }
            guard wanted, let target else {
                // WebKit reports a refused download as failed, which would end the document that is next.
                download.delegate = nil
                if wanted, case .silent(let name) = answer { documentFolderSilent(name) }
                completionHandler(nil)
                return
            }
            downloadTargets[id] = (suggestedFilename, target)
            completionHandler(target)
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, LinkPolicy.canOpenExternally(url) { NSWorkspace.shared.open(url) }
        return nil
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.begin { result in completionHandler(result == .OK ? panel.urls : nil) }
    }

    // MARK: - Helpers

    nonisolated static func unreadCount(from title: String) -> Int {
        guard title.hasPrefix("("), let close = title.firstIndex(of: ")") else { return 0 }
        return Int(title[title.index(after: title.startIndex)..<close]) ?? 0
    }
}
