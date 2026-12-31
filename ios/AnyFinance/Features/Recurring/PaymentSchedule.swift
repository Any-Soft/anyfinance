import CryptoKit
import Foundation

/// The persistent key is opaque. Names, amounts, and transaction history stay in the finance store.
struct RecurringKey: Hashable, Sendable {
    let account: AccountID
    let currency: String
    let merchant: String

    init(_ transaction: Transaction) {
        account = transaction.accountID
        currency = transaction.currencyCode.uppercased()
        merchant = transaction.merchant.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    var fingerprint: String {
        let value = "\(account.rawValue.utf8.count):\(account.rawValue)|\(currency)|\(merchant)"
        return Data(SHA256.hash(data: Data(value.utf8))).base64EncodedString()
    }
}

struct PaymentSchedule: Codable, Equatable, Sendable {
    enum Frequency: String, CaseIterable, Codable, Sendable {
        case weekly = "Weekly"
        case biweekly = "Every two weeks"
        case monthly = "Monthly"
        case quarterly = "Quarterly"
        case yearly = "Yearly"

        var tolerance: Int {
            switch self {
            case .weekly: 1
            case .biweekly: 2
            default: 3
            }
        }

        var interval: (unit: Calendar.Component, step: Int) {
            switch self {
            case .weekly: (.day, 7)
            case .biweekly: (.day, 14)
            case .monthly: (.month, 1)
            case .quarterly: (.month, 3)
            case .yearly: (.month, 12)
            }
        }
    }

    var frequency: Frequency
    var anchor: Date

    // Always step from the anchor so a short February doesn't move March 31 to March 28.
    func occurrence(_ index: Int, calendar: Calendar) -> Date {
        let interval = frequency.interval
        return calendar.date(byAdding: interval.unit, value: index * interval.step,
                             to: calendar.startOfDay(for: anchor)) ?? anchor
    }

    private func index(near date: Date, calendar: Calendar) -> Int {
        let interval = frequency.interval
        let units = calendar.dateComponents([interval.unit], from: calendar.startOfDay(for: anchor),
                                            to: date).value(for: interval.unit) ?? 0
        return units / interval.step
    }

    func dates(in month: DateInterval, calendar: Calendar) -> [Date] {
        let start = index(near: month.start, calendar: calendar) - 1
        let end = index(near: month.end, calendar: calendar) + 1
        return (start...end).map { occurrence($0, calendar: calendar) }
            .filter { $0 >= month.start && $0 < month.end }
    }

    /// Allow for posting delays. A charge can only satisfy one occurrence.
    func dueDate(matching date: Date, calendar: Calendar) -> Date? {
        let offset = index(near: date, calendar: calendar)
        let day = calendar.startOfDay(for: date)
        for index in (offset - 1)...(offset + 1) {
            let due = occurrence(index, calendar: calendar)
            if let distance = calendar.dateComponents([.day], from: due, to: day).day,
               abs(distance) <= frequency.tolerance { return due }
        }
        return nil
    }

    /// Input is a single merchant, account, and currency, newest first.
    static func suggest(_ charges: [Transaction], today: Date, calendar: Calendar) -> Self? {
        let sample = charges.prefix(3)
        guard sample.count == 3, let newest = sample.first,
              let low = sample.map({ $0.amount.magnitude }).min(),
              let high = sample.map({ $0.amount.magnitude }).max(),
              low > 0, high <= low * 2 else { return nil }
        // Avoid calendar projections for everyday purchases and sparse, irregular merchants.
        let dates = sample.map { calendar.startOfDay(for: $0.postedDate) }
        let gaps = zip(dates, dates.dropFirst()).compactMap { later, earlier in
            calendar.dateComponents([.day], from: earlier, to: later).day
        }
        for frequency in Frequency.allCases {
            let plausible: ClosedRange<Int>
            switch frequency {
            case .weekly: plausible = 5...9
            case .biweekly: plausible = 10...18
            case .monthly: plausible = 22...37
            case .quarterly: plausible = 83...99
            case .yearly: plausible = 359...372
            }
            guard gaps.allSatisfy(plausible.contains) else { continue }
            let anchor = frequency.interval.unit == .month
                ? monthAnchor(for: sample.map(\.postedDate), calendar: calendar)
                : dayAnchor(for: sample.map(\.postedDate), gaps: gaps, step: frequency.interval.step)
            let rule = Self(frequency: frequency, anchor: anchor ?? newest.postedDate)
            let matches = sample.compactMap { rule.dueDate(matching: $0.postedDate, calendar: calendar) }
            guard matches.count == 3, let latest = matches.first else { continue }
            let index = rule.index(near: latest, calendar: calendar)
            let position = ((index - 1)...(index + 1)).first { rule.occurrence($0, calendar: calendar) == latest } ?? index
            guard matches[1] == rule.occurrence(position - 1, calendar: calendar),
                  matches[2] == rule.occurrence(position - 2, calendar: calendar),
                  let limit = calendar.date(byAdding: .day, value: frequency.tolerance,
                                            to: rule.occurrence(position + 1, calendar: calendar)),
                  calendar.startOfDay(for: today) <= limit else { continue }
            return rule
        }
        return nil
    }

    /// Two payments exactly one interval apart set the weekly or two-week rhythm. When only the earlier two
    /// agree, the newest posted early or late and must not move later payments.
    private static func dayAnchor(for dates: [Date], gaps: [Int], step: Int) -> Date? {
        guard gaps.count == 2, gaps[1] == step, gaps[0] != step else { return dates.first }
        return dates[1]
    }

    /// The largest day preserves month-end schedules through short months. The exception is two payments
    /// on the 1st and one on a month's last day: that is a bill due on the 1st that once posted early.
    private static func monthAnchor(for dates: [Date], calendar: Calendar) -> Date? {
        func day(_ date: Date) -> Int { calendar.component(.day, from: date) }
        let firsts = dates.filter { day($0) == 1 }
        let hasMonthEnd = dates.contains { date in
            calendar.date(byAdding: .day, value: 1, to: date).map(day) == 1
        }
        if firsts.count == 2, hasMonthEnd { return firsts.first }
        return dates.max { day($0) < day($1) }
    }
}
