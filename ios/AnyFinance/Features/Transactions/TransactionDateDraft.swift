import Foundation

/// An unsaved date choice. Nothing changes until `TransactionsViewModel.saveDate` succeeds.
struct TransactionDateDraft: Identifiable, Hashable, Sendable {
    let id: TransactionID
    /// The date the transaction uses now.
    let savedDate: Date
    /// The bank's date and its display text when the draft opened; nil when there is no saved override to reset.
    let originalDate: Date?
    let originalDateText: String?
    let calendar: Calendar
    let locale: Locale
    var selection: Date {
        // Picking another day replaces a reset. The picker may also rewrite the same day with another time.
        didSet { if !calendar.isDate(selection, inSameDayAs: oldValue) { resetsToOriginal = false } }
    }
    /// The user asked for the bank's date, whatever it is when the draft is saved.
    private(set) var resetsToOriginal = false

    init(id: TransactionID, savedDate: Date, originalDate: Date?, originalDateText: String?, calendar: Calendar, locale: Locale) {
        self.id = id
        self.savedDate = savedDate
        self.originalDate = originalDate
        self.originalDateText = originalDateText
        self.calendar = calendar
        self.locale = locale
        selection = savedDate
    }

    /// Only the day counts; the picker may keep or drop the time.
    /// A reset counts even on the same day, because it removes the saved override.
    var hasChanges: Bool { resetsToOriginal || !calendar.isDate(selection, inSameDayAs: savedDate) }

    var canReset: Bool { originalDate != nil && !resetsToOriginal }

    /// Changes the draft only. The user still has to save.
    mutating func resetToOriginal() {
        guard let originalDate else { return }
        selection = originalDate
        resetsToOriginal = true
    }

    /// The override to save; nil restores the bank's date. Picking the bank's own day also restores it, but only if
    /// that is still the bank's day: after a sync moves it, the picked day is an explicit choice.
    func dateOverride(latestOriginal: Date?) -> CalendarDay? {
        if resetsToOriginal { return nil }
        if let originalDate, let latestOriginal, calendar.isDate(selection, inSameDayAs: originalDate),
           calendar.isDate(selection, inSameDayAs: latestOriginal) { return nil }
        return CalendarDay(selection, timeZone: calendar.timeZone)
    }
}
