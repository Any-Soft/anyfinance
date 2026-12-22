import Foundation

/// Caps date-section headers for transaction lists: `TODAY`, `YESTERDAY`, a short weekday for the rest of
/// the past week (`THU`), and `FEBRUARY 26` for anything older (the year is added only when it is not this year).
/// Pure and injectable (calendar, locale, "now"), so it is unit-tested with fixed values.
struct DateSectionTitle: Sendable {
    var calendar: Calendar
    var locale: Locale
    var now: Date

    init(now: Date = .now, calendar: Calendar = .current, locale: Locale = .current) {
        self.now = now
        self.calendar = calendar
        self.locale = locale
    }

    func title(for day: Date) -> String {
        let today = calendar.startOfDay(for: now)
        let target = calendar.startOfDay(for: day)
        let daysAgo = calendar.dateComponents([.day], from: target, to: today).day ?? 0
        switch daysAgo {
        case 0: return "TODAY"
        case 1: return "YESTERDAY"
        case 2...6: return format("EEE", target).uppercased(with: locale)
        default:
            let sameYear = calendar.component(.year, from: target) == calendar.component(.year, from: today)
            return format(sameYear ? "MMMMd" : "MMMMdy", target).uppercased(with: locale)
        }
    }

    private func format(_ template: String, _ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}
