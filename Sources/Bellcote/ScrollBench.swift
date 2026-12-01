#if DEBUG
import AppKit
import QuartzCore

/// DEBUG only: measures scrolling in the popover's message list. It reopens the popover, moves the pointer
/// over the list, pulls the list to the bottom, then sends trackpad flicks (with scroll phases and momentum)
/// to the list's scroll view and records the interval between frames. Start it by creating
/// `scroll-bench.cmd` in the DevEval folder (its content may give the number of flicks up, default 6; as many
/// go back down); the result goes to `scroll-bench.out.json`. Build with `./build.sh --bench`, which is
/// optimized: a debug build's numbers say little. Run it in a chat with no unread messages, since opening
/// the popover marks the open chat as read.
@MainActor final class ScrollBench: NSObject {
    /// Updated by the chat list: rows drawn and rows in the chat.
    static var rowCount = 0
    static var totalRows = 0
    /// When the list kept its offset after rows went in or out above (CACurrentMediaTime).
    static var offsetFixes: [CFTimeInterval] = []

    private let out: URL
    private var frames: [CFTimeInterval] = []
    private var link: CADisplayLink?
    private var steps: [(delay: Double, make: () -> NSEvent?)] = []
    private var startCPU: Double = 0
    private var startWall: CFTimeInterval = 0
    private var startRows = 0
    private var self_: ScrollBench?
    private weak var scroll: NSScrollView?
    private var offsets: [CGFloat] = []

    private init(out: URL) { self.out = out }

    /// `flicks` up, then as many down; a negative number only goes up. The file's content may give the number
    /// (default 6).
    static func start(writingTo out: URL, flicks: Int = 6) {
        let bench = ScrollBench(out: out)
        bench.upOnly = flicks < 0
        bench.flicks = max(1, min(abs(flicks), 60))
        bench.self_ = bench
        // Closed and opened again, as a person would before scrolling.
        NotificationCenter.default.post(name: DevEval.closePopover, object: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            NotificationCenter.default.post(name: DevEval.showPopover, object: nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) { bench.begin() }
    }

    private func begin() {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0 is NSPanel && $0.frame.height > 200 }),
              let scroll = Self.largestScrollView(in: window.contentView) else {
            finish(error: "no-popover-or-scroll-view")
            return
        }
        self.scroll = scroll
        // Pointer over the list, as when a person scrolls with the trackpad.
        let inWindow = scroll.convert(NSPoint(x: scroll.bounds.midX, y: scroll.bounds.midY), to: nil)
        let onScreen = window.convertPoint(toScreen: inWindow)
        let mainHeight = NSScreen.screens.first?.frame.height ?? 0
        let cgPoint = CGPoint(x: onScreen.x, y: mainHeight - onScreen.y)
        CGWarpMouseCursorPosition(cgPoint)

        // Flicks up (towards older rows), then as many down: 0.25 s of finger movement and 0.6 s of momentum each.
        var plan: [(Double, () -> NSEvent?)] = []
        let tick = 1.0 / 120
        // Not measured: long pulls to the bottom with pauses, so every run starts at the newest message.
        for _ in 0..<8 {
            plan.append((tick, { Self.event(dy: 0, phase: .began, momentum: 0, at: cgPoint) }))
            for _ in 0..<20 { plan.append((tick, { Self.event(dy: -500, phase: .changed, momentum: 0, at: cgPoint) })) }
            plan.append((tick, { Self.event(dy: 0, phase: .ended, momentum: 0, at: cgPoint) }))
            plan.append((0.5, { nil }))
        }
        plan.append((1.0, { nil }))
        plan.append((0, { [weak self] in self?.startMeasuring(); return nil }))
        for flick in 0..<(upOnly ? flicks : flicks * 2) {
            let sign: Double = flick < flicks ? 1 : -1
            plan.append((tick, { Self.event(dy: 0, phase: .mayBegin, momentum: 0, at: cgPoint) }))
            plan.append((tick, { Self.event(dy: 0, phase: .began, momentum: 0, at: cgPoint) }))
            for _ in 0..<30 { plan.append((tick, { Self.event(dy: sign * 24, phase: .changed, momentum: 0, at: cgPoint) })) }
            plan.append((tick, { Self.event(dy: 0, phase: .ended, momentum: 0, at: cgPoint) }))
            var v = 24.0
            plan.append((tick, { [v] in Self.event(dy: sign * v, phase: [], momentum: 1, at: cgPoint) }))
            for _ in 0..<72 {
                v *= 0.95
                plan.append((tick, { [v] in Self.event(dy: sign * v, phase: [], momentum: 2, at: cgPoint) }))
            }
            plan.append((tick, { Self.event(dy: 0, phase: [], momentum: 3, at: cgPoint) }))
            plan.append((0.3, { nil }))
        }
        steps = plan
        self.window = window
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.next() }
    }

    private weak var window: NSWindow?
    private var flicks = 6
    private var upOnly = false

    private func startMeasuring() {
        startRows = Self.rowCount
        Self.offsetFixes = []
        startCPU = Self.processCPU()
        startWall = CACurrentMediaTime()
        guard let view = window?.contentView else { return }
        let link = view.displayLink(target: self, selector: #selector(frame(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func next() {
        guard !steps.isEmpty else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.finish(error: nil) }
            return
        }
        let step = steps.removeFirst()
        // Straight to the list's scroll view: posting to the app's own queue drops events that have no window,
        // and posting through the window server needs the Accessibility permission.
        if let event = step.make() { scroll?.scrollWheel(with: event) }
        DispatchQueue.main.asyncAfter(deadline: .now() + step.delay) { self.next() }
    }

    @objc private func frame(_ link: CADisplayLink) {
        frames.append(link.timestamp)
        if let scroll { offsets.append(scroll.contentView.bounds.origin.y) }
    }

    private func finish(error: String?) {
        link?.invalidate()
        link = nil
        var result: [String: Any] = [:]
        if let error {
            result["ok"] = false
            result["error"] = error
        } else {
            let wall = CACurrentMediaTime() - startWall
            let intervals = zip(frames.dropFirst(), frames).map { ($0 - $1) * 1000 }.sorted()
            func pct(_ p: Double) -> Double {
                intervals.isEmpty ? 0 : intervals[min(intervals.count - 1, Int(Double(intervals.count) * p))]
            }
            result = [
                "ok": true,
                "seconds": round(wall * 100) / 100,
                "frames": frames.count,
                "fps": round(Double(frames.count) / wall * 10) / 10,
                "p50ms": round(pct(0.5) * 10) / 10,
                "p95ms": round(pct(0.95) * 10) / 10,
                "p99ms": round(pct(0.99) * 10) / 10,
                "maxms": round((intervals.last ?? 0) * 10) / 10,
                "over25ms": intervals.filter { $0 > 25 }.count,
                "over50ms": intervals.filter { $0 > 50 }.count,
                "hitchms": round(intervals.filter { $0 > 25 }.reduce(0, +)),
                "cpuPercent": round((Self.processCPU() - startCPU) / wall * 1000) / 10,
                "rowsBefore": startRows,
                "rowsAfter": Self.rowCount,
                "totalRows": Self.totalRows,
                // Seconds since the epoch, to line up with screen captures taken alongside.
                "offsetFixes": Self.offsetFixes.map { Date().timeIntervalSince1970 - (CACurrentMediaTime() - $0) },
                "offsetMin": Int(offsets.min() ?? 0),
                "offsetMax": Int(offsets.max() ?? 0),
                "travel": Int(zip(offsets.dropFirst(), offsets).map { abs($0 - $1) }.reduce(0, +))
            ]
        }
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]) {
            let tmp = out.appendingPathExtension("tmp")
            try? data.write(to: tmp)
            try? FileManager.default.removeItem(at: out)
            try? FileManager.default.moveItem(at: tmp, to: out)
        }
        self_ = nil
    }

    private static func event(dy: Double, phase: NSEvent.Phase, momentum: Int64, at point: CGPoint) -> NSEvent? {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                               wheel1: Int32(dy.rounded()), wheel2: 0, wheel3: 0) else { return nil }
        cg.location = point
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: dy)
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: dy)
        var p: Int64 = 0
        if phase.contains(.mayBegin) { p = 128 }
        if phase.contains(.began) { p = 1 }
        if phase.contains(.changed) { p = 2 }
        if phase.contains(.ended) { p = 4 }
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: p)
        cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        return NSEvent(cgEvent: cg)
    }

    private static func largestScrollView(in view: NSView?) -> NSScrollView? {
        guard let view else { return nil }
        var best: NSScrollView?
        var stack = [view]
        while let v = stack.popLast() {
            if let s = v as? NSScrollView, !s.isHidden,
               s.frame.height > (best?.frame.height ?? 0),
               !(s.documentView is NSTextView),
               !String(describing: type(of: s)).contains("WK") {
                best = s
            }
            stack.append(contentsOf: v.subviews)
        }
        return best
    }

    private static func processCPU() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
            + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }
}
#endif
