import Foundation

/// Runs a call that may wait for a system service or a network volume outside the main thread, where it would
/// freeze the app. Not on Swift's own threads either: a few calls that never return would use them all up.
enum SystemCall {
    private static let queue = DispatchQueue(label: "bellcote.system-call", qos: .userInitiated, attributes: .concurrent)

    static func run<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in queue.async { done.resume(returning: work()) } }
    }

    /// nil when the call takes longer than `limit`; it then still holds its thread until it returns.
    @MainActor static func run<T: Sendable>(within limit: Duration, _ work: @escaping @Sendable () -> T) async -> T? {
        await value(of: Task { await run(work) }, within: limit)
    }

    /// The task's value, or nil when it takes longer than `limit`. The task itself goes on.
    @MainActor static func value<T: Sendable>(of task: Task<T, Never>, within limit: Duration) async -> T? {
        let (answers, answer) = AsyncStream.makeStream(of: T?.self)
        let waiting = Task { answer.yield(await task.value) }
        let timer = Task {
            try? await Task.sleep(for: limit)
            answer.yield(nil)
        }
        defer {
            waiting.cancel()
            timer.cancel()
        }
        for await first in answers { return first }
        return nil
    }
}
