import Foundation
import Testing
@testable import Bellcote

@MainActor
struct LoginItemTests {
    private struct Refused: Error {}

    /// The system service once never answered, and the app froze with it.
    @Test func aSilentSystemDoesNotBlockTheApp() async {
        let gate = DispatchSemaphore(value: 0)
        let item = LoginItem(system: .init(isEnabled: { gate.wait(); return true }, set: { _ in }))
        let asking = Task { await item.refresh() }
        while !item.isBusy { await Task.yield() }
        #expect(item.isEnabled == nil) // the main actor still runs
        #expect(await item.set(false) == nil)
        let second = Task { await item.refresh() } // waits for the same answer instead of asking again
        await Task.yield()
        gate.signal()
        await asking.value
        await second.value
        #expect(item.isEnabled == true)
        #expect(!item.isBusy)
    }

    @Test func aRefusalKeepsTheRealState() async {
        let item = LoginItem(system: .init(isEnabled: { false }, set: { _ in throw Refused() }))
        #expect(await item.set(true) is Refused)
        #expect(item.isEnabled == false)
        #expect(!item.isBusy)
    }
}
