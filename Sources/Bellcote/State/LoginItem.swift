import Foundation
import Observation
import ServiceManagement

/// Launch at login. macOS answers these calls through a system service that sometimes doesn't reply; asked on
/// the main thread, the whole app froze (seen live, 2026-12). So they go through `SystemCall`.
@MainActor @Observable final class LoginItem {
    struct System: Sendable {
        var isEnabled: @Sendable () -> Bool = { SMAppService.mainApp.status == .enabled }
        var set: @Sendable (Bool) throws -> Void = {
            if $0 { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        }
    }

    static let shared = LoginItem()

    /// nil until macOS has answered once.
    private(set) var isEnabled: Bool?
    /// True while macOS hasn't answered yet; nothing else is changed meanwhile.
    private(set) var isBusy = false

    private let system: System
    @ObservationIgnored private var running: Task<Error?, Never>?

    init(system: System = System()) { self.system = system }

    func refresh() async {
        // An answer already on its way is this one's answer too.
        if let running { _ = await running.value } else { _ = await ask { _ in nil } }
    }

    /// The error when macOS refuses, for example because the app isn't in Applications.
    func set(_ on: Bool) async -> Error? {
        guard !isBusy else { return nil }
        return await ask { system in
            do { try system.set(on) } catch { return error }
            return nil
        }
    }

    private func ask(_ change: @escaping @Sendable (System) -> Error?) async -> Error? {
        isBusy = true
        let system = system
        let task = Task { () -> Error? in
            let (enabled, error) = await SystemCall.run { () -> (Bool, Error?) in
                let error = change(system)
                return (system.isEnabled(), error)
            }
            isEnabled = enabled
            isBusy = false
            running = nil
            return error
        }
        running = task
        return await task.value
    }
}
