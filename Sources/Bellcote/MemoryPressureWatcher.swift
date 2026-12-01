import Dispatch

/// Calls back when macOS reports memory pressure, so caches that can be rebuilt are let go before
/// the system starts compressing or killing processes (WebKit's content process first).
@MainActor final class MemoryPressureWatcher {
    private let source: DispatchSourceMemoryPressure

    init(onPressure: @escaping @MainActor (_ critical: Bool) -> Void) {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak source] in
            let critical = source?.data.contains(.critical) ?? false
            MainActor.assumeIsolated { onPressure(critical) }
        }
        source.activate()
        self.source = source
    }

    deinit { source.cancel() }
}
