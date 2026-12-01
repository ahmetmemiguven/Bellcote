import Foundation
import Testing
@testable import Bellcote

@MainActor
struct DayDividerTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return c
    }
    private let english = Locale(identifier: "en_US")
    /// 1 December 2026, 12:00 in Istanbul (a Tuesday).
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12))! }

    private func ymd(_ y: Int, _ m: Int, _ d: Int) -> DateComponents { DateComponents(year: y, month: m, day: d) }

    @Test func parsesEachLocaleForm() {
        #expect(DayDivider.day("17.11.2026", order: .dayMonth, calendar: calendar) == ymd(2026, 11, 17))
        #expect(DayDivider.day("1.12.2026", order: .dayMonth, calendar: calendar) == ymd(2026, 12, 1))
        #expect(DayDivider.day("11/17/2026", order: .monthDay, calendar: calendar) == ymd(2026, 11, 17))
        #expect(DayDivider.day("17/11/2026", order: .dayMonth, calendar: calendar) == ymd(2026, 11, 17))
        #expect(DayDivider.day("17.11.26", order: .dayMonth, calendar: calendar) == ymd(2026, 11, 17))
        #expect(DayDivider.day("2026-11-17", order: .dayMonth, calendar: calendar) == ymd(2026, 11, 17))
        #expect(DayDivider.day("", order: .dayMonth, calendar: calendar) == nil)
        #expect(DayDivider.day("09:38", order: .dayMonth, calendar: calendar) == nil)
        #expect(DayDivider.day("31.02.2026", order: .dayMonth, calendar: calendar) == nil)
    }

    @Test func orderComesFromTheDatesThenTheLocale() {
        #expect(DayDivider.order(of: ["1.12.2026"], fallback: .monthDay) == .dayMonth)
        #expect(DayDivider.order(of: ["1/2/2026", "17/11/2026"], fallback: .monthDay) == .dayMonth)
        #expect(DayDivider.order(of: ["1/2/2026", "11/17/2026"], fallback: .dayMonth) == .monthDay)
        // Ambiguous dates: the newest one read closer to today (1 December 2026) wins.
        #expect(DayDivider.order(of: ["12/1/2026"], now: now, calendar: calendar,
                                 fallback: .dayMonth) == .monthDay)
        #expect(DayDivider.order(of: ["2/12/2026", "12/1/2026"], now: now, calendar: calendar,
                                 fallback: .dayMonth) == .monthDay)
        #expect(DayDivider.order(of: ["1/12/2026"], now: now, calendar: calendar,
                                 fallback: .monthDay) == .dayMonth)
        #expect(DayDivider.order(of: ["1/1/2026"], now: now, calendar: calendar, fallback: .monthDay) == .monthDay)
        #expect(DayDivider.localeOrder(Locale(identifier: "en_US")) == .monthDay)
        #expect(DayDivider.localeOrder(Locale(identifier: "tr_TR")) == .dayMonth)
        #expect(DayDivider.localeOrder(Locale(identifier: "en_GB")) == .dayMonth)
    }

    @Test func labelsFollowWhatsApp() {
        let label = { DayDivider.label(for: $0, now: now, calendar: calendar, locale: english) }
        #expect(label(ymd(2026, 12, 1)) == String(localized: "Today"))
        #expect(label(ymd(2026, 11, 30)) == String(localized: "Yesterday"))
        #expect(label(ymd(2026, 11, 26)) == "Thursday")
        #expect(label(ymd(2026, 11, 17)) == "November 17")
        #expect(label(ymd(2025, 12, 31)) == "December 31, 2025")
    }

    private func msg(_ id: String, day: String, sender: String = "", system: Bool = false) -> ChatMessage {
        ChatMessage(id: id, system: system, outgoing: false, text: id, media: day.isEmpty,
                    time: "", sender: sender, quote: "", status: "", day: day)
    }

    @Test func separatorGoesAboveTheFirstMessageOfEachDay() {
        let rows = NativeChatView.rows([
            msg("1", day: "23.11.2026"), msg("2", day: "23.11.2026"),
            msg("3", day: ""),                 // a sticker: stays on 23.11
            msg("s", day: "", system: true),   // a system notice gets none
            msg("4", day: "30.11.2026"),
            msg("5", day: "1.12.2026"), msg("6", day: "1.12.2026"),
        ], now: now, calendar: calendar, locale: english)
        #expect(rows.map(\.dayLabel) == ["November 23", nil, nil, nil, String(localized: "Yesterday"),
                                         String(localized: "Today"), nil])
    }

    @Test func anUndatedFirstMessageOfADayStaysWithTheDayBefore() {
        // Known limit: a sticker opening a new day has no date, so the separator comes after it.
        let rows = NativeChat_rows([msg("1", day: "30.11.2026"), msg("2", day: ""), msg("3", day: "1.12.2026")])
        #expect(rows.map(\.dayLabel) == [String(localized: "Yesterday"), nil, String(localized: "Today")])
    }

    @Test func orderComesFromTheWholeChatNotTheWindow() {
        let chat = [msg("1", day: "11/30/2026"), msg("2", day: "12/1/2026")]
        let rows = NativeChatView.rows([chat[1]], chat: chat, now: now, calendar: calendar, locale: english)
        #expect(rows.map(\.dayLabel) == [String(localized: "Today")])
    }

    @Test func aDayStartedAboveTheWindowGetsNoSecondSeparator() {
        let chat = [msg("a", day: "1.12.2026"), msg("s", day: ""), msg("b", day: "1.12.2026")]
        let rows = NativeChatView.rows([chat[1], chat[2]], chat: chat, now: now, calendar: calendar, locale: english)
        #expect(rows.map(\.dayLabel) == [nil, nil])
    }

    private func NativeChat_rows(_ messages: [ChatMessage]) -> [NativeChatView.Row] {
        NativeChatView.rows(messages, now: now, calendar: calendar, locale: english)
    }

    @Test func senderShowsAgainAfterASeparator() {
        let rows = NativeChatView.rows([msg("1", day: "30.11.2026", sender: "Ali"),
                                        msg("2", day: "1.12.2026", sender: "Ali"),
                                        msg("3", day: "1.12.2026", sender: "Ali")],
                                       now: now, calendar: calendar, locale: english)
        #expect(rows.map(\.showSender) == [true, true, false])
    }

    @Test func messagesWithoutDatesGetNoSeparator() {
        let rows = NativeChatView.rows([msg("1", day: ""), msg("2", day: "")], now: now, calendar: calendar)
        #expect(rows.allSatisfy { $0.dayLabel == nil })
    }
}
