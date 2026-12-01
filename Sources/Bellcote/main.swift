import AppKit

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() } // top-level code runs on the main thread
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
