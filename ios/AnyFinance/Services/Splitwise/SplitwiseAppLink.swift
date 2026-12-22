import Foundation

/// Opening the Splitwise app, and nothing more.
///
/// Splitwise documents no URL scheme and no prefill deep link (docs/splitwise.md, "No-API mode"). `splitwise://` is
/// undocumented but evidenced in shipping apps, so we only ever open the bare scheme (the app, no path, no query) and
/// fall back to the App Store page when the app isn't installed. Foundation only, so it is unit-testable anywhere.
enum SplitwiseAppLink {
    /// Must also be listed in Info.plist `LSApplicationQueriesSchemes` for `canOpenURL` to answer truthfully.
    static let scheme = "splitwise"
    static let appURL = URL(string: "splitwise://") ?? URL(fileURLWithPath: "/")
    static let appStoreURL = URL(string: "https://apps.apple.com/us/app/splitwise/id458023433") ?? URL(fileURLWithPath: "/")

    /// The app when it can be opened, else its App Store page.
    static func openTarget(canOpenApp: Bool) -> URL { canOpenApp ? appURL : appStoreURL }
}

/// The text "Copy & open Splitwise" puts on the pasteboard, e.g. `Din Tai Fung, $84.20, Nov 12`.
enum SplitwiseShareText {
    /// - Parameters:
    ///   - amount: any sign; the absolute value is shown, always with two decimals.
    ///   - date: shown as "Nov 12", plus the year when it isn't in `now`'s year.
    static func format(
        description: String, amount: Decimal, currencyCode: String, date: Date, note: String? = nil,
        calendar: Calendar = .current, locale: Locale = .current, now: Date = Date()
    ) -> String {
        let name = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)

        var dateStyle = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        dateStyle = dateStyle.month(.abbreviated).day()
        if !sameYear { dateStyle = dateStyle.year() }

        var line = [name.isEmpty ? "Expense" : name, money(amount, currencyCode: currencyCode, locale: locale), dateStyle.format(date)]
            .joined(separator: ", ")
        if !trimmedNote.isEmpty { line += "\n" + trimmedNote }
        return line
    }

    /// |amount| to two decimals in the currency's format for the locale.
    static func money(_ amount: Decimal, currencyCode: String, locale: Locale) -> String {
        amount.magnitude.formatted(
            .currency(code: currencyCode).locale(locale).precision(.fractionLength(2))
        )
    }
}
