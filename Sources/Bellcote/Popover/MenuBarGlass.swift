import AppKit

// A status item can't draw outside its own area and glass inside it has nothing to refract, so a click-through panel
// above the menu bar draws the icon.

/// Calls back on every display refresh while running. Debug builds log how evenly the frames came.
@MainActor final class GlassTicker: NSObject {
    private let name: String
    private let onTick: (CGFloat) -> Void
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    #if DEBUG
    private var gaps: [Double] = []
    private var work: [Double] = []
    #endif

    init(name: String, onTick: @escaping (CGFloat) -> Void) {
        self.name = name
        self.onTick = onTick
    }

    func start(in view: NSView) {
        guard link == nil else { return }
        last = 0
        #if DEBUG
        gaps = []
        work = []
        #endif
        let link = view.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        guard link != nil else { return }
        link?.invalidate()
        link = nil
        #if DEBUG
        report()
        #endif
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = last == 0 ? link.duration : now - last
        #if DEBUG
        if last != 0 { gaps.append(dt) }
        let start = CACurrentMediaTime()
        defer { work.append(CACurrentMediaTime() - start) }
        #endif
        last = now
        // After a long stall the motion goes on from where it was instead of jumping.
        onTick(CGFloat(min(dt, 0.05)))
    }

    #if DEBUG
    private func report() {
        guard let dir = ProcessInfo.processInfo.environment["BELLCOTE_DEV_EVAL_DIR"], !gaps.isEmpty else { return }
        let total = gaps.reduce(0, +)
        let late = gaps.filter { $0 > 0.025 }.count
        let line = String(format: "%@ frames=%d seconds=%.2f fps=%.1f late=%d worst=%.1fms work=%.2fms\n", name, gaps.count,
                          total, Double(gaps.count) / total, late, (gaps.max() ?? 0) * 1000,
                          work.reduce(0, +) / Double(work.count) * 1000)
        let url = URL(fileURLWithPath: dir).appendingPathComponent("menu-bar-glass.log")
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }
    #endif
}

@MainActor func makeClearGlass() -> NSGlassEffectView {
    let glass = NSGlassEffectView()
    glass.style = .clear
    glass.contentView = NSView()
    return glass
}

/// The bright line around clear glass. Glass loses its own in a window without the active look, and the public-API-only build
/// can't ask for that look (see `GlassPanel`), so there the rim is drawn.
@MainActor private final class GlassRim {
    #if NO_PRIVATE_API
    static let needed = true
    #else
    static let needed = false
    #endif
    let layer = CALayer()

    init() {
        layer.borderWidth = 0.75
        layer.borderColor = NSColor.white.withAlphaComponent(0.32).cgColor
        layer.isHidden = true
    }

    func place(_ rect: CGRect, strength: CGFloat) {
        layer.isHidden = !Self.needed || strength <= 0
        guard !layer.isHidden else { return }
        layer.frame = rect
        layer.cornerRadius = rect.height / 2
        layer.opacity = Float(min(1, strength))
    }
}

@MainActor final class MenuBarGlass {
    struct Content: Equatable {
        var avatars: [ChatSummary] = []
        var text = ""
    }

    @MainActor private final class Avatar {
        let layer = CALayer()
        /// What the layer shows; the picture can arrive later.
        var chat: ChatSummary?
        var x: GlassSpring
        var y = GlassSpring(0)
        var scale: GlassSpring
        var opacity: GlassSpring
        /// The glass around an avatar on its way up; gone once it has melted into the pill.
        var drop: NSGlassEffectView?
        let rim = GlassRim()

        init(x: CGFloat, scale: CGFloat, opacity: CGFloat) {
            self.x = GlassSpring(x)
            self.scale = GlassSpring(scale)
            self.opacity = GlassSpring(opacity)
        }

        var settled: Bool {
            drop == nil && x.settled() && y.settled() && scale.settled(0.01) && opacity.settled(0.01)
        }
    }

    private let panel: GlassPanel
    private let container = NSGlassEffectContainerView()
    private let shapes = NSView()
    private let pill = makeClearGlass()
    private let content = NSView()
    private let clip = CALayer()
    private let rim = GlassRim()
    private let icon = CALayer()
    private let label = CATextLayer()
    private weak var button: NSStatusBarButton?

    private var shown = Content()
    private var waiting: Content?
    private var avatars: [String: Avatar] = [:]
    private var width = GlassSpring(0)
    private var pillOpacity = GlassSpring(0)
    private var iconOpacity = GlassSpring(1)
    private var textOpacity = GlassSpring(0)
    private var textWidth: CGFloat = 0
    private var focus: Int?
    private var drops = 0
    /// While the popover has the pill's glass, the pill's own stays hidden.
    private var handedOver = false
    private var blank: NSImage?
    private struct Look: Equatable { var dark: Bool, tint: CGColor?, scale: CGFloat }
    private var painted: Look?
    private var ink = NSColor.white
    private var image: NSImage?
    private var tint: NSColor?
    private var appearanceObserver: NSKeyValueObservation?
    /// The status item's right edge, and a different one it has moved to but not yet stayed at.
    private var edge: CGFloat?
    private var nextEdge: (x: CGFloat, since: CFTimeInterval)?
    private var moveObserver: NSObjectProtocol?
    private(set) var active = false
    private var activeSince: CFTimeInterval = 0
    /// It took over a moment ago.
    var justBegan: Bool { active && CACurrentMediaTime() - activeSince < 1 }
    private lazy var ticker = GlassTicker(name: "pill") { [weak self] in self?.tick($0) }

    private static let size = NSSize(width: 420, height: 130)
    private static let edge: CGFloat = 40
    private static let font = NSFont.menuBarFont(ofSize: 0)

    init() {
        panel = GlassPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        // Above the status items, below the popover, which pours out of the pill.
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        // Esc hides the app to give the focus back; the icon must stay.
        panel.canHide = false
        panel.animationBehavior = .none
        panel.setAccessibilityElement(false)

        let root = NSView(frame: NSRect(origin: .zero, size: Self.size))
        for view in [container, content] {
            view.frame = root.bounds
            root.addSubview(view)
        }
        shapes.frame = root.bounds
        container.contentView = shapes
        container.spacing = MenuBarGlassLayout.melt
        shapes.addSubview(pill)
        content.wantsLayer = true
        clip.masksToBounds = true
        label.truncationMode = .none
        clip.addSublayer(label)
        content.layer?.addSublayer(clip)
        content.layer?.addSublayer(rim.layer)
        content.layer?.addSublayer(icon)
        panel.contentView = root
    }

    // MARK: In and out

    /// True when the panel draws the icon; the button then only keeps the room for it.
    func update(_ next: Content, icon image: NSImage?, tint: NSColor?, focus: Int?, arrival: String?, on button: NSStatusBarButton) -> Bool {
        self.button = button
        self.focus = focus
        self.image = image
        self.tint = tint
        guard button.window?.occlusionState.contains(.visible) == true else {
            release()
            return false
        }
        if !active {
            begin(on: button)
        } else {
            paint()
            comeOnScreen() // the displays may have changed
        }
        let scale = panel.backingScaleFactor
        if let arrival, avatars[arrival] == nil, let chat = next.avatars.first(where: { $0.key == arrival }) {
            launchDrop(chat, scale: scale)
            waiting = next
        } else if avatars.values.contains(where: { $0.drop != nil && $0.y.target == 0 && $0.y.value < -12 }) {
            waiting = next
        } else if next != shown {
            waiting = nil
            apply(next)
        } else {
            waiting = nil // back to what is shown: nothing is left for the drop to bring
        }
        reserveRoom()
        layout()
        ticker.start(in: content)
        return true
    }

    /// Where the pill is now, in screen coordinates: the popover pours out of it.
    var pillFrame: NSRect? { active && !handedOver && pillOpacity.value > 0.5 ? panel.convertToScreen(pillRect) : nil }

    /// The room the icon takes once it has come to rest. The button is still as wide as the old pill while it shrinks.
    var settledFrame: NSRect? {
        guard active, let window = button?.window else { return nil }
        let wide = width.target, x = panel.frame.minX + Self.size.width - Self.edge
        return NSRect(x: x - wide, y: window.frame.minY, width: wide, height: window.frame.height)
    }

    /// Puts the real icon back at once.
    func release() {
        guard active else { return }
        active = false
        ticker.stop()
        // The real icon needs a moment to reach the menu bar (Control Center draws it); leave no gap before it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
            guard let self, !self.active else { return }
            self.panel.orderOut(nil)
        }
        blank = nil
        avatars.values.forEach { remove($0) }
        avatars = [:]
        waiting = nil
        shown = Content()
    }

    /// The popover is pouring out of the pill: from here on that glass is the popover's.
    func handOver() {
        handedOver = true
        layout()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.handedOver = false
            self.layout()
        }
    }

    /// The menu bar's own text color, which follows the wallpaper and the theme. Icon fill's accent goes to the logo.
    private func paint() {
        guard let button else { return }
        let dark = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let scale = panel.backingScaleFactor
        // Resolved, because the accent color can change while it stays the same `NSColor`.
        var accent: CGColor?
        button.effectiveAppearance.performAsCurrentDrawingAppearance { accent = tint?.cgColor }
        let look = Look(dark: dark, tint: accent, scale: scale)
        guard look != painted else { return }
        painted = look
        panel.appearance = button.effectiveAppearance
        label.contentsScale = scale
        ink = dark ? .white : .black
        setLabel(shown.text.trimmingCharacters(in: .whitespaces))
        let color = accent.flatMap(NSColor.init(cgColor:)) ?? ink
        guard let image else { return }
        icon.contents = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }.layerContents(forContentsScale: scale)
    }

    private func setLabel(_ text: String) {
        guard !text.isEmpty else { return }
        let string = NSAttributedString(string: text, attributes: [.font: Self.font, .foregroundColor: ink])
        textWidth = ceil(string.size().width)
        label.string = string
    }

    private func begin(on button: NSStatusBarButton) {
        active = true
        activeSince = CACurrentMediaTime()
        edge = nil
        shown = Content()
        painted = nil
        paint()
        icon.bounds = CGRect(x: 0, y: 0, width: MenuBarGlassLayout.avatar, height: MenuBarGlassLayout.avatar)
        width = GlassSpring(MenuBarGlassLayout.pillWidth(avatars: 0, textWidth: 0))
        pillOpacity = GlassSpring(0)
        pillOpacity.target = 1
        iconOpacity = GlassSpring(1)
        textOpacity = GlassSpring(0)
        textWidth = 0
        layout()
        panel.orderFrontRegardless()
        guard moveObserver == nil else { return }
       appearanceObserver = button.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, self.active else { return }
                self.paint()
            }
        }
        // Icons to the right can come and go while the pill is still.
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: button.window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.active else { return }
                self.comeOnScreen()
                self.ticker.start(in: self.content)
            }
        }
    }

    /// At launch the status item is still off screen and gets its place a moment later. The panel started out there
    /// with it, and a window off screen gets no frames, so the ticker would never bring it over.
    private func comeOnScreen() {
        guard MenuBarGlassPolicy.stranded(panel: panel.frame, screens: NSScreen.screens.map(\.frame)) else { return }
        ticker.stop() // its display link belongs to no screen
        edge = nil
        nextEdge = nil
        layout()
    }

    // MARK: Content

    private func launchDrop(_ chat: ChatSummary, scale: CGFloat) {
        drops += 1
        // It lands at the pill's right end, which stays put while the pill grows to the left.
        let landing = -MenuBarGlassLayout.inset - MenuBarGlassLayout.avatar / 2
        let avatar = Avatar(x: landing + (drops.isMultiple(of: 2) ? 22 : -26), scale: 0.1, opacity: 0)
        avatar.x.target = landing
        avatar.y = GlassSpring(-MenuBarGlassLayout.dropDepth)
        avatar.y.target = 0
        avatar.scale.target = 1
        avatar.opacity.target = 1
        let glass = makeClearGlass()
        shapes.addSubview(glass)
        avatar.drop = glass
        add(avatar, chat, scale: scale)
    }

    private func add(_ avatar: Avatar, _ chat: ChatSummary, scale: CGFloat) {
        let size = MenuBarGlassLayout.avatar
        draw(chat, in: avatar, scale: scale)
        avatar.layer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        content.layer?.addSublayer(avatar.rim.layer)
        content.layer?.addSublayer(avatar.layer)
        avatars[chat.key] = avatar
    }

    private func draw(_ chat: ChatSummary, in avatar: Avatar, scale: CGFloat) {
        guard avatar.chat != chat else { return }
        avatar.chat = chat
        avatar.layer.contents = AppDelegate.avatarStack([chat], focus: nil, size: MenuBarGlassLayout.avatar)
            .layerContents(forContentsScale: scale)
    }

    private func remove(_ avatar: Avatar) {
        avatar.layer.removeFromSuperlayer()
        avatar.rim.layer.removeFromSuperlayer()
        avatar.drop?.removeFromSuperview()
    }

    private func apply(_ next: Content) {
        let m = MenuBarGlassLayout.self
        let text = next.text.trimmingCharacters(in: .whitespaces)
        if text != shown.text.trimmingCharacters(in: .whitespaces) || shown.text.isEmpty {
            if text.isEmpty {
                textOpacity.target = 0
            } else {
                setLabel(text)
                textOpacity = GlassSpring(0)
                textOpacity.target = 1
            }
        }
        width.target = m.pillWidth(avatars: next.avatars.count, textWidth: text.isEmpty ? 0 : textWidth)
        iconOpacity.target = next.avatars.isEmpty ? 1 : 0
        let keys = Set(next.avatars.map(\.key))
        for (key, avatar) in avatars where !keys.contains(key) {
            avatar.opacity.target = 0
            avatar.scale.target = 0.6
        }
        let from = next.avatars.last.flatMap { avatars[$0.key]?.x.value }
        for (i, chat) in next.avatars.enumerated() {
            let x = -width.target + m.inset + m.avatar / 2 + CGFloat(i) * AvatarStackLayout.step(size: m.avatar)
            if avatars[chat.key] == nil {
                add(Avatar(x: from ?? x, scale: 0.6, opacity: 0), chat, scale: panel.backingScaleFactor)
            }
            guard let avatar = avatars[chat.key] else { continue }
            draw(chat, in: avatar, scale: panel.backingScaleFactor)
            avatar.x.target = x
            avatar.scale.target = 1
            avatar.opacity.target = 1
        }
        shown = next
    }

    /// The menu bar makes room at once when the pill grows, and closes up only after it has shrunk.
    private func reserveRoom() {
        guard let button else { return }
        let m = MenuBarGlassLayout.self
        var wide = max(width.target, width.value)
        if let waiting {
            let text = waiting.text.trimmingCharacters(in: .whitespaces)
            let textWidth = text.isEmpty ? 0 : ceil(NSAttributedString(string: text, attributes: [.font: Self.font]).size().width)
            wide = max(wide, m.pillWidth(avatars: waiting.avatars.count, textWidth: textWidth))
        }
        let size = NSSize(width: ceil(wide) - 8, height: m.avatar)
        if blank?.size != size { blank = NSImage(size: size, flipped: false) { _ in true } }
        if button.image !== blank || !button.title.isEmpty {
            button.title = ""
            button.image = blank
        }
    }

    // MARK: Frames

    private func tick(_ dt: CGFloat) {
        guard active else { return }
        let morph: (CGFloat, CGFloat) = (0.42, 1)
        let flight: (CGFloat, CGFloat) = (0.66, 1)
        width.step(dt, response: morph.0, damping: morph.1)
        pillOpacity.step(dt, response: 0.3, damping: 1)
        iconOpacity.step(dt, response: 0.25, damping: 1)
        // New text waits for the pill to open up and for the avatar to get past it.
        let open = width.value > width.target - 40 && avatars.values.allSatisfy { abs($0.x.value - $0.x.target) < 16 }
        if textOpacity.target == 0 || open { textOpacity.step(dt, response: 0.3, damping: 1) }
        for (key, avatar) in avatars {
            let (response, damping) = avatar.drop == nil ? morph : flight
            avatar.x.step(dt, response: response, damping: damping)
            avatar.y.step(dt, response: response, damping: damping)
            avatar.scale.step(dt, response: 0.3, damping: 1)
            avatar.opacity.step(dt, response: 0.2, damping: 1)
            if let drop = avatar.drop, avatar.y.value > -3 {
                // Inside the pill now: its glass is the pill's glass.
                drop.removeFromSuperview()
                avatar.rim.layer.isHidden = true
                avatar.drop = nil
                let landed = waiting ?? shown
                waiting = nil
                apply(landed)
            }
            if avatar.opacity.target == 0, avatar.opacity.value < 0.01 {
                remove(avatar)
                avatars[key] = nil
            }
        }
        layout()
        let settled = width.settled() && pillOpacity.settled(0.01) && iconOpacity.settled(0.01)
            && textOpacity.settled(0.01) && avatars.values.allSatisfy(\.settled) && nextEdge == nil
        guard settled else { return }
        width.finish()
        layout()
        reserveRoom()
        ticker.stop() // a still pill costs nothing per frame
    }

    private var pillRect: NSRect {
        let height = MenuBarGlassLayout.pillHeight
        let w = max(height, width.value)
        return NSRect(x: Self.size.width - Self.edge - w, y: centerY - height / 2, width: w, height: height)
    }

    private var centerY: CGFloat {
        (button?.window).map { $0.frame.midY - panel.frame.minY } ?? Self.size.height - 18
    }

    /// Follows the status item: items to its right can come and go.
    private func place() {
        guard let window = button?.window else { return }
        // A status item that changes its width first grows to the right and is moved back a few frames later, so a
        // new edge counts only once it has stayed.
        let now = CACurrentMediaTime(), x = window.frame.maxX
        if edge == nil { edge = x }
        if x == edge {
            nextEdge = nil
        } else if nextEdge?.x != x {
            nextEdge = (x, now)
        } else if let since = nextEdge?.since, now - since > 0.35 {
            edge = x
            nextEdge = nil
        }
        let origin = NSPoint(x: (edge ?? x) - 3 - Self.size.width + Self.edge,
                             y: window.frame.maxY - Self.size.height)
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    }

    func layout() {
        guard active else { return }
        place()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let rect = pillRect
        pill.frame = rect
        pill.cornerRadius = rect.height / 2
        pill.isHidden = handedOver
        rim.place(rect, strength: handedOver ? 0 : pillOpacity.value)
        clip.frame = rect
        clip.cornerRadius = rect.height / 2
        let images = AvatarStackLayout.width(count: max(1, shown.avatars.count), size: MenuBarGlassLayout.avatar)
        let lineHeight = ceil(Self.font.ascender - Self.font.descender)
        label.frame = CGRect(x: MenuBarGlassLayout.inset + images + MenuBarGlassLayout.textGap,
                             y: (rect.height - lineHeight) / 2, width: textWidth + 4, height: lineHeight)
        label.opacity = Float(min(1, max(0, textOpacity.value)))
        icon.position = CGPoint(x: rect.maxX - rect.width + MenuBarGlassLayout.inset + MenuBarGlassLayout.avatar / 2, y: rect.midY)
        icon.opacity = Float(min(1, max(0, iconOpacity.value)))
        for (key, avatar) in avatars {
            let scale = max(0.01, avatar.scale.value)
            let center = CGPoint(x: rect.maxX + avatar.x.value, y: rect.midY + avatar.y.value)
            avatar.layer.position = center
            avatar.layer.transform = CATransform3DMakeScale(scale, scale, 1)
            avatar.layer.opacity = Float(min(1, max(0, avatar.opacity.value)))
            let index = shown.avatars.firstIndex { $0.key == key }
            if avatar.drop != nil {
                avatar.layer.zPosition = 20
            } else if let index { // one that is fading out keeps its place
                avatar.layer.zPosition = index == focus ? 10 : CGFloat(index + 1)
            }
            if let drop = avatar.drop {
                let side = MenuBarGlassLayout.pillHeight * scale
                drop.frame = NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
                drop.cornerRadius = side / 2
                // Gone by the time the drop touches the pill: two outlines would cross where the glass is one.
                avatar.rim.place(drop.frame, strength: (-avatar.y.value - MenuBarGlassLayout.pillHeight) / 12)
            }
        }
    }
}

// MARK: - The popover pouring out of the icon

/// Owns the popover panel's view tree: the popover's own glass and a second piece of glass
/// at the icon, in one container, so the two melt together while the popover grows out of it. The panel reaches up
/// over the menu bar only while it moves.
@MainActor final class PopoverFlow {
    /// Shows the content at its full size behind a window of the glass's size: laying the chat out again on every
    /// frame would cost far more, and the messages would rewrap.
    private final class ClipView: NSView {
        weak var inner: NSView?
        var fixed: NSSize? { didSet { needsLayout = true } }
        override func layout() {
            super.layout()
            let size = fixed ?? bounds.size
            inner?.frame = NSRect(x: (bounds.width - size.width) / 2, y: bounds.height - size.height,
                                  width: size.width, height: size.height)
        }
    }

    private let panel: NSPanel
    private let glass: NSGlassEffectView
    private let content: NSView
    private let container = NSGlassEffectContainerView()
    private let shapes = NSView()
    private let neck = makeClearGlass()
    private let clip = ClipView()

    private var left = GlassSpring(0), right = GlassSpring(0), top = GlassSpring(0), bottom = GlassSpring(0)
    private var neckWidth = GlassSpring(0)
    private var contentOpacity = GlassSpring(0)
    private var source = NSRect.zero
    /// Where the icon comes to rest: the neck of a wide pill shrinks towards it.
    private var home: CGFloat = 0
    private var target = NSRect.zero
    private var opening = false
    private var completion: (() -> Void)?
    private(set) var running = false
    private lazy var ticker = GlassTicker(name: "popover") { [weak self] in self?.tick($0) }

    init(panel: NSPanel, glass: NSGlassEffectView, content: NSView) {
        self.panel = panel
        self.glass = glass
        self.content = content
        clip.wantsLayer = true
        clip.layer?.masksToBounds = true
        clip.layer?.cornerCurve = .continuous
        clip.layer?.cornerRadius = GlassPopoverLayout.cornerRadius
        glass.contentView = clip
        content.translatesAutoresizingMaskIntoConstraints = true
        content.autoresizingMask = []
        clip.addSubview(content)
        clip.inner = content
        // Esc hides the app right after the close starts, and a hidden window gets no frames to finish it with.
        panel.canHide = false
        panel.contentView = container
        container.contentView = shapes
        shapes.addSubview(glass)
        glass.frame = shapes.bounds
        glass.autoresizingMask = [.width, .height]
    }

    func open(from source: NSRect, home: CGFloat, to target: NSRect, completion: @escaping () -> Void) {
        panel.alphaValue = 1
        if !running {
            self.source = source
            self.home = home
            set(source)
            neckWidth = GlassSpring(source.width)
            contentOpacity = GlassSpring(0)
        }
        start(opening: true, target: target, completion: completion)
        aim(target)
        neckWidth.target = 0
        contentOpacity.target = 1
    }

    func close(to source: NSRect, completion: @escaping () -> Void) {
        self.source = source
        home = source.midX
        if !running {
            target = panel.frame
            set(target)
            neckWidth = GlassSpring(0)
            contentOpacity = GlassSpring(1)
        }
        start(opening: false, target: target, completion: completion)
        aim(source)
        neckWidth.target = source.width
        contentOpacity.target = 0
    }

    /// The chat's height changed on the way.
    func retarget(_ frame: NSRect) {
        target = frame
        clip.fixed = frame.size
        if opening { aim(frame) }
        cover()
    }

    private func set(_ r: NSRect) {
        (left, right, top, bottom) = (GlassSpring(r.minX), GlassSpring(r.maxX), GlassSpring(r.maxY), GlassSpring(r.minY))
    }

    private func aim(_ r: NSRect) {
        (left.target, right.target, top.target, bottom.target) = (r.minX, r.maxX, r.maxY, r.minY)
    }

    private func start(opening: Bool, target: NSRect, completion: @escaping () -> Void) {
        self.opening = opening
        self.target = target
        self.completion = completion
        if !running {
            running = true
            glass.autoresizingMask = []
            shapes.addSubview(neck)
            container.spacing = 22
        }
        neck.style = glass.style
        neck.tintColor = glass.tintColor
        clip.fixed = target.size
        cover()
        ticker.start(in: shapes)
    }

    /// The panel covers the popover and the icon, with some room around them.
    private func cover() {
        let frame = target.union(source).insetBy(dx: -14, dy: -14)
        panel.setFrame(frame, display: false)
        layout()
    }

    private func tick(_ dt: CGFloat) {
        // The top lets go of the menu bar first and the bottom falls last, like a drop.
        let pace: CGFloat = opening ? 1 : 0.72
        top.step(dt, response: 0.30 * pace, damping: 1)
        left.step(dt, response: 0.40 * pace, damping: 1)
        right.step(dt, response: 0.40 * pace, damping: 1)
        bottom.step(dt, response: 0.46 * pace, damping: 1)
        neckWidth.step(dt, response: opening ? 0.5 : 0.3, damping: 1)
        let grown = (top.value - bottom.value) / max(1, target.height)
        if !opening || grown > 0.45 { contentOpacity.step(dt, response: opening ? 0.3 : 0.16, damping: 1) }
        layout()
        // Back at the icon the drop dissolves into it instead of vanishing at once.
        if !opening { panel.alphaValue = min(1, max(0, (top.value - bottom.value - source.height) / 60)) }
        guard [left, right, top, bottom].allSatisfy({ $0.settled(0.5) }), contentOpacity.settled(0.01),
              neckWidth.settled(0.5) else { return }
        finish()
    }

    private func finish() {
        running = false
        ticker.stop()
        neck.removeFromSuperview()
        container.spacing = 0
        content.alphaValue = 1
        clip.fixed = nil
        panel.setFrame(target, display: false) // also when closed, or the chat would be laid out at the covering size
        glass.frame = shapes.bounds
        glass.cornerRadius = GlassPopoverLayout.cornerRadius
        clip.layer?.cornerRadius = GlassPopoverLayout.cornerRadius
        glass.autoresizingMask = [.width, .height]
        glass.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        let done = completion
        completion = nil
        done?()
    }

    private func layout() {
        let origin = panel.frame.origin
        let rect = NSRect(x: left.value - origin.x, y: bottom.value - origin.y,
                          width: max(4, right.value - left.value), height: max(4, top.value - bottom.value))
        let radius = min(GlassPopoverLayout.cornerRadius, min(rect.width, rect.height) / 2)
        glass.frame = rect
        glass.cornerRadius = radius
        clip.layer?.cornerRadius = radius
        content.alphaValue = min(1, max(0, contentOpacity.value))
        let w = max(0, neckWidth.value)
        neck.isHidden = w < 3
        let h = min(source.height, max(w, 3))
        let middle = home + (source.midX - home) * min(1, w / max(1, source.width))
        neck.frame = NSRect(x: middle - w / 2 - origin.x, y: source.midY - h / 2 - origin.y, width: max(w, 3), height: h)
        neck.cornerRadius = min(w, h) / 2
    }
}
