import Foundation

/// A day on the calendar with no time or time zone, such as the date a user chose for a transaction.
/// Stored as `yyyy-MM-dd`, so it stays the same day when the device changes time zone.
struct CalendarDay: Hashable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    /// The day `date` falls on in `timeZone`.
    init(_ date: Date, timeZone: TimeZone = .current) {
        let parts = Self.calendar(timeZone).dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 1970
        month = parts.month ?? 1
        day = parts.day ?? 1
    }

    /// Nil unless `text` is a real `yyyy-MM-dd` day.
    init?(storage text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2],
              DateComponents(calendar: Self.calendar(.gmt), year: year, month: month, day: day).isValidDate else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    var storage: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// Noon on this day, like imported date-only transactions. Noon exists on every day, including clock changes.
    func date(in timeZone: TimeZone = .current) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: 12)
        return Self.calendar(timeZone).date(from: parts) ?? .distantPast
    }

    /// Always Gregorian, whatever calendar the device displays.
    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
