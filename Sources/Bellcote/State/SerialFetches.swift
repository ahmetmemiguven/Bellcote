import Foundation

/// Coalesces jobs by key and runs them one at a time. Document downloads need this: a WebKit download
/// doesn't say which request it belongs to (its file name can differ from the card's), so only one
/// document may be awaited at once.
@MainActor final class SerialFetches<Value: Sendable> {
    private var running: [String: Task<Value, Never>] = [:]
    private var tail: Task<Value, Never>?

    func isRunning(_ key: String) -> Bool { running[key] != nil }
    var isIdle: Bool { running.isEmpty }

    func run(_ key: String, _ work: @escaping @MainActor () async -> Value) async -> Value {
        if let task = running[key] { return await task.value }
        let previous = tail
        let task = Task { @MainActor () -> Value in
            _ = await previous?.value
            return await work()
        }
        running[key] = task
        tail = task
        let value = await task.value
        if running[key] == task { running[key] = nil }
        return value
    }
}
