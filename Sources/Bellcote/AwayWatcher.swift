import AppKit

/// Reports when nobody can see the screen: the display sleeps, another user's session comes to the
/// front (Fast User Switching), or the screen locks.
@MainActor final class AwayWatcher {
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    /// `onSystemWake`: the Mac itself woke from sleep (not just the display), so time asleep isn't away time.
    /// `onSystemWillSleep`: a timer due during sleep would fire on wake before `onSystemWake` arrives.
    init(onChange: @escaping @MainActor (AwaySignal, Bool) -> Void,
         onSystemWillSleep: @escaping @MainActor () -> Void,
         onSystemWake: @escaping @MainActor () -> Void) {
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil,
                                                        queue: .main) { _ in
            MainActor.assumeIsolated { onSystemWillSleep() }
        })
        workspaceObservers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil,
                                                        queue: .main) { _ in
            MainActor.assumeIsolated { onSystemWake() }
        })
        let workspaceEvents: [(Notification.Name, AwaySignal, Bool)] = [
            (NSWorkspace.screensDidSleepNotification, .displayAsleep, true),
            (NSWorkspace.screensDidWakeNotification, .displayAsleep, false),
            (NSWorkspace.sessionDidResignActiveNotification, .sessionInactive, true),
            (NSWorkspace.sessionDidBecomeActiveNotification, .sessionInactive, false),
        ]
        workspaceObservers += workspaceEvents.map { name, signal, on in
            workspace.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { onChange(signal, on) }
            }
        }
        let distributed = DistributedNotificationCenter.default()
        let lockEvents: [(String, Bool)] = [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)]
        distributedObservers = lockEvents.map { name, on in
            distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { onChange(.locked, on) }
            }
        }
    }

    deinit {
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        distributedObservers.forEach(DistributedNotificationCenter.default().removeObserver)
    }
}
