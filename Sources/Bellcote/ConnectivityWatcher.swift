import AppKit
import Network

/// Reports when the network comes back after being down, and when the Mac wakes from sleep.
@MainActor final class ConnectivityWatcher {
    private let monitor = NWPathMonitor()
    private var wasOnline: Bool?
    /// True until the first report says otherwise.
    var isOnline: Bool { wasOnline ?? true }
    private var wakeObserver: NSObjectProtocol?

    init(onReconnect: @escaping @MainActor () -> Void) {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let cameBack = self.wasOnline == false && online
                    self.wasOnline = online
                    if cameBack { onReconnect() }
                }
            }
        }
        monitor.start(queue: .global(qos: .utility))
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            // Wi-Fi usually needs a few seconds after wake.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { MainActor.assumeIsolated { onReconnect() } }
        }
    }

    deinit {
        monitor.cancel()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }
}
