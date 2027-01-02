#if DEBUG
import Foundation
import WebKit
import os

private let log = Logger(subsystem: AppIdentity.bundleID, category: "deveval")

/// DEBUG only: runs each *.js file dropped into BELLCOTE_DEV_EVAL_DIR on the page and writes <name>.out.json.
/// A file is a function body that may `await` and must `return` a JSON value. Write it under another
/// name and rename it to `.js`, so a half-written file is never read.
@MainActor final class DevEval {
    static let showPopover = Notification.Name("BellcoteDevShowPopover")
    static let closePopover = Notification.Name("BellcoteDevClosePopover")
    static let showSettings = Notification.Name("BellcoteDevShowSettings")
    /// Demo mode: a sample chat receives a message (`incoming-message.cmd`).
    static let simulateIncoming = Notification.Name("BellcoteDevSimulateIncoming")
    /// Scripted popover actions for recording demo videos. The file's text is the argument, passed in
    /// `userInfo` under "cmd" (the file name without `.cmd`) and "arg".
    static let scripted = Notification.Name("BellcoteDevScripted")
    static let scriptedCommands = ["open-chat", "search", "open-result", "exit-search", "type", "send", "theme", "tint", "access", "welcome", "typing", "click", "scroll", "settings", "menu-bar-mode", "density", "popover-interrupt"]

    private let dir: URL
    /// Weak, and replaced when the page is torn down and rebuilt (screen-off pause).
    weak var webView: WKWebView?
    private var timer: Timer?
    private var running = Set<String>()

    /// `webView` is nil in demo mode: the popover commands still work, scripts answer "no-webview".
    static func startIfRequested(webView: WKWebView?) -> DevEval? {
        guard let path = ProcessInfo.processInfo.environment["BELLCOTE_DEV_EVAL_DIR"],
              !path.isEmpty else { return nil }
        let eval = DevEval(dir: URL(fileURLWithPath: path, isDirectory: true), webView: webView)
        eval.start()
        return eval
    }

    private init(dir: URL, webView: WKWebView?) {
        self.dir = dir
        self.webView = webView
    }

    private func start() {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        log.notice("dev eval: \(self.dir.path, privacy: .public)")
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func poll() {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for (cmd, note) in [("show-popover.cmd", DevEval.showPopover), ("close-popover.cmd", DevEval.closePopover),
                           ("show-settings.cmd", DevEval.showSettings),
                           ("incoming-message.cmd", DevEval.simulateIncoming)]
            where names.contains(cmd) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(cmd))
            NotificationCenter.default.post(name: note, object: nil)
        }
        for cmd in Self.scriptedCommands where names.contains(cmd + ".cmd") {
            let file = dir.appendingPathComponent(cmd + ".cmd")
            let arg = ((try? String(contentsOf: file, encoding: .utf8)) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            try? FileManager.default.removeItem(at: file)
            NotificationCenter.default.post(name: DevEval.scripted, object: nil, userInfo: ["cmd": cmd, "arg": arg])
        }
        if names.contains("scroll-bench.cmd") {
            let file = dir.appendingPathComponent("scroll-bench.cmd")
            let flicks = Int(((try? String(contentsOf: file, encoding: .utf8)) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)) ?? 6
            try? FileManager.default.removeItem(at: file)
            ScrollBench.start(writingTo: dir.appendingPathComponent("scroll-bench.out.json"), flicks: flicks)
        }
        for name in names.sorted() where name.hasSuffix(".js") && !running.contains(name) {
            let file = dir.appendingPathComponent(name)
            guard let source = try? String(contentsOf: file, encoding: .utf8) else { continue }
            try? FileManager.default.removeItem(at: file)
            run(source, name: String(name.dropLast(3)))
        }
    }

    private func run(_ source: String, name: String) {
        guard let webView else { write(["ok": false, "error": "no-webview"], name: name); return }
        running.insert(name + ".js")
        webView.callAsyncJavaScript(source, arguments: [:], in: nil, in: .page) { [weak self] result in
            guard let self else { return }
            self.running.remove(name + ".js")
            switch result {
            case .success(let value):
                self.write(["ok": true, "value": Self.jsonSafe(value)], name: name)
            case .failure(let error):
                self.write(["ok": false, "error": "\(error)"], name: name)
            }
        }
    }

    private static func jsonSafe(_ value: Any?) -> Any {
        guard let value, !(value is NSNull) else { return NSNull() }
        if JSONSerialization.isValidJSONObject([value]) { return value }
        return String(describing: value)
    }

    private func write(_ object: [String: Any], name: String) {
        let out = dir.appendingPathComponent(name + ".out.json")
        let tmp = dir.appendingPathComponent(name + ".out.json.tmp")
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
        do {
            try data.write(to: tmp)
            try? FileManager.default.removeItem(at: out)
            try FileManager.default.moveItem(at: tmp, to: out)
        } catch {
            log.error("dev eval write failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
#endif
