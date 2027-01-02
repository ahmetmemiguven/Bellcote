import Foundation
import Testing
@testable import Bellcote

/// The date pill over the list: the day of the topmost visible message.
@MainActor
struct StickyDateTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12))! }

    private func days(_ counts: [(day: String, count: Int)]) -> [ChatMessage] {
        var out: [ChatMessage] = []
        for (day, count) in counts {
            for _ in 0..<count {
                var msg = ChatMessage(id: "r\(out.count)", system: false, outgoing: false, text: "x", media: false,
                                      time: "10:00", sender: "", quote: "", status: "")
                msg.day = day
                out.append(msg)
            }
        }
        return out
    }

    private func label(_ shown: [ChatMessage], _ window: RowWindow, above: Set<String>) -> String? {
        NativeChatView.stickyLabel(shown: shown, window: window, above: above, now: now, calendar: calendar,
                                   locale: Locale(identifier: "en_US"))
    }

    private func separators(_ shown: [ChatMessage]) -> [String] {
        NativeChatView.rows(shown, now: now, calendar: calendar, locale: Locale(identifier: "en_US")).compactMap(\.dayLabel)
    }

    @Test func showsTheLastSeparatorAboveTheTop() {
        let shown = days([("12/13/2026", 5), ("12/14/2026", 5)])
        var window = RowWindow()
        window.showNewest(shown)
        let labels = separators(shown)
        #expect(labels.count == 2)
        #expect(label(shown, window, above: []) == nil)
        #expect(label(shown, window, above: ["r0"]) == labels[0])
        #expect(label(shown, window, above: ["r0", "r5"]) == labels[1])
    }

    @Test func aDayThatBeganInTheRowsNotDrawnStillShows() {
        let shown = days([("12/13/2026", 151)])
        var window = RowWindow()
        window.showNewest(shown)
        #expect(window.hasHidden(shown))
        #expect(label(shown, window, above: []) == separators(shown)[0])
    }

    @Test func aRowThatLostItsSeparatorNoLongerCounts() {
        // r45 was the first row of its day until older rows of that day loaded above it.
        let shown = days([("12/13/2026", 30), ("12/14/2026", 71)])
        var window = RowWindow()
        window.showNewest(shown)
        window.reveal(shown, count: shown.count)
        #expect(!window.hasHidden(shown))
        #expect(label(shown, window, above: ["r0", "r45"]) == separators(shown)[0])
    }

    @Test func aNewDayAtTheWindowsTopIsItsOwnSeparator() {
        let shown = days([("12/13/2026", 20), ("12/14/2026", RowWindow.initial)])
        var window = RowWindow()
        window.showNewest(shown)
        #expect(label(shown, window, above: []) == nil)
        #expect(label(shown, window, above: ["r20"]) == separators(shown)[1])
    }
}
