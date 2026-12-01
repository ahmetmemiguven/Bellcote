import Foundation

/// Day separators in the open chat ("Today", "Yesterday", "Monday", "17 November").
///
/// WhatsApp Web draws its own dividers outside the message rows, and not before every day (live,
/// 2026-12: none above today's messages), so they are built here from each message's date instead.
/// That date comes from `data-pre-plain-text` in the page's locale: "17.11.2026" (Turkish, German),
/// "11/17/2026" (US English), "17/11/2026" (UK English), sometimes with a two-digit year.
enum DayDivider {
    enum Order: Equatable { case dayMonth, monthDay }

    /// The order of day and month in the chat's dates. A part above 12 settles it; a date with dots or
    /// dashes is day first. When every date fits both ways, the newest one decides: a chat's newest
    /// message is never in the future and is usually recent, so the reading closer to `now` wins
    /// ("12/1/2026" on 1 December is 1 December, not 12 January). A tie falls back to the system locale.
    static func order<S: Sequence<String>>(of raws: S, now: Date = .now, calendar: Calendar = .current,
                      fallback: Order = localeOrder()) -> Order {
        var newest: String?
        for raw in raws {
            guard let parts = numbers(raw) else { continue }
            if parts.separator != "/" { return .dayMonth }
            if parts.values[0] > 12 { return .dayMonth }
            if parts.values[1] > 12 { return .monthDay }
            newest = raw
        }
        guard let newest else { return .dayMonth }
        func distance(_ order: Order) -> Int? {
            guard let day = day(newest, order: order, calendar: calendar), let date = calendar.date(from: day),
                  let days = calendar.dateComponents([.day], from: date, to: calendar.startOfDay(for: now)).day,
                  days >= 0 else { return nil }
            return days
        }
        switch (distance(.dayMonth), distance(.monthDay)) {
        case let (d?, m?): return d == m ? fallback : (d < m ? .dayMonth : .monthDay)
        case (_?, nil): return .dayMonth
        case (nil, _?): return .monthDay
        case (nil, nil): return fallback
        }
    }

    static func localeOrder(_ locale: Locale = .current) -> Order {
        let format = DateFormatter.dateFormat(fromTemplate: "dMy", options: 0, locale: locale) ?? "d/M/y"
        guard let d = format.firstIndex(of: "d"), let m = format.firstIndex(of: "M") else { return .dayMonth }
        return m < d ? .monthDay : .dayMonth
    }

    /// The calendar day of a raw date, or nil when it isn't one.
    static func day(_ raw: String, order: Order, calendar: Calendar = .current) -> DateComponents? {
        guard let parts = numbers(raw) else { return nil }
        let (first, second, year) = (parts.values[0], parts.values[1], parts.values[2])
        var components = DateComponents()
        components.year = year < 100 ? 2000 + year : year
        components.month = order == .monthDay ? first : second
        components.day = order == .monthDay ? second : first
        guard let date = calendar.date(from: components),
              calendar.dateComponents([.year, .month, .day], from: date) == components else { return nil }
        return components
    }

    /// "Today", "Yesterday", the weekday within the past week, otherwise the date (with the year
    /// when it isn't this year), in the app's language.
    @MainActor static func label(for day: DateComponents, now: Date, calendar: Calendar = .current,
                                 locale: Locale = appLocale) -> String {
        guard let date = calendar.date(from: day) else { return "" }
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: date, to: today).day ?? 0
        if days == 0 { return String(localized: "Today") }
        if days == 1 { return String(localized: "Yesterday") }
        let template = (2...6).contains(days) ? "EEEE"
            : calendar.component(.year, from: date) == calendar.component(.year, from: today) ? "dMMMM" : "dMMMMy"
        return formatter(template, locale: locale, calendar: calendar).string(from: date)
    }

    /// Rows are rebuilt on every render of the chat, so formatters are made once per template.
    @MainActor private static var formatters: [String: DateFormatter] = [:]

    @MainActor private static func formatter(_ template: String, locale: Locale, calendar: Calendar) -> DateFormatter {
        let key = "\(template)|\(locale.identifier)|\(calendar.identifier)|\(calendar.timeZone.identifier)"
        if let cached = formatters[key] { return cached }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        formatters[key] = formatter
        return formatter
    }

    /// The language the app's strings are shown in, so dates match "Today" and "Yesterday".
    static var appLocale: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
    }

    private static func numbers(_ raw: String) -> (separator: Character, values: [Int])? {
        guard let separator = raw.first(where: { ".-/".contains($0) }) else { return nil }
        let values = raw.split(separator: separator).map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard values.count == 3, values.allSatisfy({ $0 != nil }) else { return nil }
        let ints = values.compactMap { $0 }
        // A year-first date ("2026-11-17") becomes day-month-year.
        if ints[0] > 999 { return (".", [ints[2], ints[1], ints[0]]) }
        return (separator, ints)
    }
}
