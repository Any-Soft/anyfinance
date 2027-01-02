import Foundation

/// Keep edits local until Apply; invalid amount text must never silently clear a filter.
struct TransactionFilterDraft {
    var selection: TransactionFilter
    var minimumText: String
    var maximumText: String
    let calendar: Calendar
    let locale: Locale

    init(_ selection: TransactionFilter, calendar: Calendar = .current, locale: Locale = .current) {
        self.selection = selection
        self.calendar = calendar
        self.locale = locale
        minimumText = selection.minimumAmount?.formatted(.number.grouping(.never).locale(locale)) ?? ""
        maximumText = selection.maximumAmount?.formatted(.number.grouping(.never).locale(locale)) ?? ""
    }

    var validationMessage: String? {
        if !minimumText.trimmingCharacters(in: .whitespaces).isEmpty, amount(minimumText) == nil {
            return "Enter a minimum amount of zero or greater, without currency symbols or thousands separators."
        }
        if !maximumText.trimmingCharacters(in: .whitespaces).isEmpty, amount(maximumText) == nil {
            return "Enter a maximum amount of zero or greater, without currency symbols or thousands separators."
        }
        if let minimum = amount(minimumText), let maximum = amount(maximumText), minimum > maximum {
            return "Maximum amount must be at least the minimum."
        }
        if let start = selection.startDate, let end = selection.endDate,
           calendar.startOfDay(for: start) > calendar.startOfDay(for: end) {
            return "End date must be on or after the start date."
        }
        return nil
    }

    var filter: TransactionFilter? {
        guard validationMessage == nil else { return nil }
        var result = selection
        result.name = result.name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.minimumAmount = amount(minimumText)
        result.maximumAmount = amount(maximumText)
        return result
    }

    private func amount(_ text: String) -> Decimal? {
        let input = text.trimmingCharacters(in: .whitespaces)
        let separator = NSRegularExpression.escapedPattern(for: locale.decimalSeparator ?? ".")
        let pattern = "^(?:[0-9]+(?:\(separator)[0-9]*)?|\(separator)[0-9]+)$"
        guard input.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return Decimal(string: input, locale: locale)
    }
}
