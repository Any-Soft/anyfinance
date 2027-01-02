import Foundation

/// An unsaved date choice. Nothing changes until `TransactionsViewModel.saveDate` succeeds.
struct TransactionDateDraft: Identifiable, Hashable, Sendable {
    let id: TransactionID
    /// The date the transaction uses now.
    let savedDate: Date
    /// The bank's date and its display text; nil when the saved date is already the bank's.
    let originalDate: Date?
    let originalDateText: String?
    let calendar: Calendar
    let locale: Locale
    var selection: Date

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
    var hasChanges: Bool { !calendar.isDate(selection, inSameDayAs: savedDate) }

    var canReset: Bool {
        guard let originalDate else { return false }
        return !calendar.isDate(selection, inSameDayAs: originalDate)
    }

    /// Changes the draft only. The user still has to save.
    mutating func resetToOriginal() {
        if let originalDate { selection = originalDate }
    }
}
