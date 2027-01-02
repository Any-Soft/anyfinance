import Foundation
import Observation

/// The two bits of UIKit "Copy & open Splitwise" needs, behind a seam so the model is testable (tests inject a fake;
/// the app uses `UIKitSplitwiseHandoff`).
@MainActor
protocol SplitwiseHandoff {
    func copy(_ text: String)
    /// `UIApplication.canOpenURL`: truthful only because `splitwise` is in Info.plist `LSApplicationQueriesSchemes`.
    func canOpen(_ url: URL) -> Bool
    func open(_ url: URL)
}

/// Does nothing and can't open anything: the default for previews and tests that don't exercise the handoff.
@MainActor
struct InertSplitwiseHandoff: SplitwiseHandoff {
    func copy(_ text: String) {}
    func canOpen(_ url: URL) -> Bool { false }
    func open(_ url: URL) {}
}

/// Which "Add to Splitwise" sheet to present.
enum SplitwiseAddSheet: Identifiable {
    case api(SplitwiseSheetModel)
    case manual(SplitwiseManualSheetModel)

    var id: ObjectIdentifier {
        switch self {
        case .api(let model): ObjectIdentifier(model)
        case .manual(let model): ObjectIdentifier(model)
        }
    }
}

/// The no-API "Add to Splitwise" form: an editable amount, description, date and note, a live preview of the text,
/// "Copy & open Splitwise", and "Mark as added". Nothing is sent anywhere by this model; the pasteboard and opener
/// are injected. Logic lives here, never in the view.
@MainActor
@Observable
final class SplitwiseManualSheetModel: Identifiable {
    let transactionID: TransactionID
    let currencyCode: String
    /// Why we're in manual mode when it's a fallback from an error; nil for the plain no-key case.
    let reason: SplitwiseAddMode.Reason?
    var descriptionText: String
    var costText: String
    var date: Date
    var note: String

    private(set) var didCopy = false
    private(set) var didMark = false

    @ObservationIgnored private let handoff: any SplitwiseHandoff
    @ObservationIgnored private let onMarked: @MainActor (SplitwiseLink) -> Void
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let locale: Locale
    /// Formats the copied date; the date picker uses it too, so both show the same day.
    @ObservationIgnored let calendar: Calendar

    /// `costText` is the |amount| to two decimals (the API sheet's format), so a switch from the API sheet carries over.
    init(
        transactionID: TransactionID, description: String, costText: String, currencyCode: String, date: Date,
        note: String = "", reason: SplitwiseAddMode.Reason? = nil,
        handoff: any SplitwiseHandoff, onMarked: @escaping @MainActor (SplitwiseLink) -> Void,
        now: @escaping () -> Date = { Date() }, locale: Locale = .current, calendar: Calendar = .current
    ) {
        self.transactionID = transactionID
        self.descriptionText = description
        self.costText = costText
        self.currencyCode = currencyCode
        self.date = date
        self.note = note
        self.reason = reason
        self.handoff = handoff
        self.onMarked = onMarked
        self.now = now
        self.locale = locale
        self.calendar = calendar
    }

    /// Fresh from a transaction: the amount is the absolute value, the description is the merchant.
    convenience init(
        transactionID: TransactionID, merchant: String, amount: Decimal, currencyCode: String, date: Date,
        reason: SplitwiseAddMode.Reason? = nil,
        handoff: any SplitwiseHandoff, onMarked: @escaping @MainActor (SplitwiseLink) -> Void,
        now: @escaping () -> Date = { Date() }, locale: Locale = .current, calendar: Calendar = .current
    ) {
        self.init(
            transactionID: transactionID, description: merchant,
            costText: SplitwiseMoney.string(cents: SplitwiseMoney.cents(fromAmount: amount)),
            currencyCode: currencyCode, date: date, reason: reason, handoff: handoff, onMarked: onMarked,
            now: now, locale: locale, calendar: calendar
        )
    }

    // MARK: Derived

    var amount: Decimal? {
        guard let cents = SplitwiseMoney.parseHundredths(costText), cents > 0 else { return nil }
        return Decimal(cents) / 100
    }

    /// The block that gets copied; nil while the amount isn't valid.
    var shareText: String? {
        guard let amount else { return nil }
        return SplitwiseShareText.format(
            description: descriptionText, amount: amount, currencyCode: currencyCode, date: date, note: note,
            calendar: calendar, locale: locale, now: now()
        )
    }

    var validationMessage: String? { amount == nil ? "Enter an amount greater than zero." : nil }
    var canCopy: Bool { shareText != nil }
    /// The reason line shown under the preview, only for a fallback from an error or a missing plan.
    var reasonText: String? { reason?.explanation }

    // MARK: Intents

    /// Copies the text, then opens the Splitwise app (or its App Store page when it isn't installed). True when copied.
    @discardableResult
    func copyAndOpen() -> Bool {
        guard let text = shareText else { return false }
        handoff.copy(text)
        handoff.open(SplitwiseAppLink.openTarget(canOpenApp: handoff.canOpen(SplitwiseAppLink.appURL)))
        didCopy = true
        return true
    }

    /// Records a manual link (a local flag; nothing is sent to Splitwise).
    func markAdded() {
        guard !didMark else { return }
        didMark = true
        onMarked(.manual(transactionID: transactionID, currencyCode: currencyCode, createdAt: now()))
    }
}
