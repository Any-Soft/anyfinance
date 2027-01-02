import Foundation
import Observation

/// Transaction detail, ready to render (date + posting status, merchant + amount, tags, account, notes).
struct TransactionDetailModel: Identifiable, Hashable, Sendable {
    let id: TransactionID
    let merchant: String
    let amount: Decimal
    let currencyCode: String
    let isPending: Bool
    /// "Wednesday, November 6" (year included only when it is not the current year).
    let dateText: String
    /// "Regular transaction" / "Income transaction" / "Transfer transaction".
    let heading: String
    let kind: TransactionKind
    var amountKind: AmountKind { AmountKind(transactionKind: kind) }
    /// Every assigned tag, in order; empty when untagged.
    let tags: [TagPillModel]
    let accountID: AccountID
    let accountName: String
    /// Last digits, when the provider gave them.
    let accountMask: String?
    /// Omit redundant text in the sheet only. Rules and search still use the raw record.
    let originalDescription: String?
    let notes: String?
    struct AppliedRule: Hashable, Sendable {
        let label: String
        let title: String
        let rule: CategorizationRule?
    }
    let appliedRules: [AppliedRule]
    var splitwise: SplitwiseDetail = .none
}

/// The Splitwise part of a transaction's detail, ready to render.
struct SplitwiseDetail: Hashable, Sendable {
    /// FinanceKit records must stay on-device, including when no API key is needed to share.
    var allowsSharing = true
    /// Already added: shows "In Splitwise" and requires an explicit "Add again".
    var isLinked = false
    /// The link was marked by hand (copy & open): no expense id, so no API delete and no expense page.
    var isManual = false
    /// A working Splitwise key is saved on this device (API adding and removing need it).
    var isConnected = false
    /// "In Splitwise · your share $34.15" (API) or "Marked as added to Splitwise" (manual) when linked.
    var summary: String?
    /// The expense's web page; nil for a manual link (it opens the app instead).
    var expenseURL: URL?
    /// Why an action is unavailable, or how Add works right now, in words; nil when there is nothing to say.
    var note: String?

    /// Eligible transactions use the API with a working key, else copy & open.
    var canAdd: Bool { allowsSharing && !isLinked }
    /// An API link can be added again only while connected; a manual link always can (reopens the manual sheet).
    var canAddAgain: Bool { allowsSharing && isLinked && (isManual || isConnected) }
    /// Deleting in Splitwise is an API call: never for a manual link.
    var canRemove: Bool { isLinked && !isManual && isConnected }
    /// "Unmark" drops a manual link locally.
    var canUnmark: Bool { isLinked && isManual }

    static let none = SplitwiseDetail()
}

/// Transactions: the grouped, filtered, searched list and transaction details.
@MainActor
@Observable
final class TransactionsViewModel {
    private let store: FinanceStore
    private let appState: AppState
    private let now: () -> Date
    private let calendar: Calendar
    private let locale: Locale
    /// Nil in previews and tests that don't exercise Splitwise: treated as "not connected".
    private let splitwise: SplitwiseController?
    private let handoff: any SplitwiseHandoff

    /// Shown in an alert on the detail when a Splitwise action fails (remove, or a refused second add).
    var splitwiseMessage: String?
    private(set) var isRemovingFromSplitwise = false

    init(
        store: FinanceStore, appState: AppState, splitwise: SplitwiseController? = nil,
        handoff: any SplitwiseHandoff = InertSplitwiseHandoff(),
        now: @escaping () -> Date = { Date() }, calendar: Calendar = .current, locale: Locale = .current
    ) {
        self.store = store
        self.appState = appState
        self.splitwise = splitwise
        self.handoff = handoff
        self.now = now
        self.calendar = calendar
        self.locale = locale
    }

    // MARK: Filter and search (state lives in AppState so it survives a fold)

    var filter: TransactionFilter {
        get { appState.transactionFilter }
        set { appState.transactionFilter = newValue }
    }

    var searchText: String {
        get { appState.searchText }
        set { appState.searchText = newValue }
    }

    var isLoading: Bool { store.loadState == .loading && store.transactions.isEmpty }

    // MARK: List

    /// Transactions matching the filter and search text.
    var filteredTransactions: [Transaction] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let categories = store.categoryLookup
        let accounts = store.accountNameLookup
        return store.transactions.filter { transaction in
            guard filter.matches(transaction, categories: categories, calendar: calendar) else { return false }
            guard !query.isEmpty else { return true }
            return Self.matches(
                transaction, query: query,
                tagNames: TagPillModel.pills(for: transaction, categories: categories).map(\.name),
                accountName: accounts[transaction.accountID]
            )
        }
    }

    /// Matches the merchant, the bank text, ANY of the tag names, or the account.
    static func matches(_ transaction: Transaction, query: String, tagNames: [String], accountName: String?) -> Bool {
        transaction.merchant.localizedStandardContains(query)
            || transaction.originalDescription.localizedStandardContains(query)
            || tagNames.contains { $0.localizedStandardContains(query) }
            || (accountName?.localizedStandardContains(query) ?? false)
    }

    /// Single-tag spelling.
    static func matches(_ transaction: Transaction, query: String, tagName: String, accountName: String?) -> Bool {
        matches(transaction, query: query, tagNames: [tagName], accountName: accountName)
    }

    /// Caps-date sections of ready rows, newest first.
    var sections: [TransactionSection] {
        sections(for: filteredTransactions)
    }

    func sections(for transactions: [Transaction], showsAccount: Bool = true, limit: Int? = nil) -> [TransactionSection] {
        TransactionSectioner(titles: DateSectionTitle(now: now(), calendar: calendar, locale: locale)).sections(
            from: transactions, categories: store.categoryLookup, accountNames: store.accountNameLookup,
            showsAccount: showsAccount, limit: limit, splitwiseLinked: store.splitwiseLinkedIDs
        )
    }

    var isEmpty: Bool { filteredTransactions.isEmpty }

    var emptyMessage: String {
        if !searchText.isEmpty { return "Nothing matches your search." }
        return !filter.isActive ? "Synced transactions will appear here." : "Nothing matches this filter."
    }

    // MARK: Detail

    func deleteTransaction(_ id: TransactionID) async throws {
        try await store.deleteTransaction(id)
        if appState.selectedTransactionID == id { appState.selectedTransactionID = nil }
    }

    func ruleDraft(for id: TransactionID) -> RuleDraft? {
        store.transaction(id).map { RuleDraft(transaction: $0) }
    }

    /// A type-only rule can leave tags from an earlier rule in place. Show both origins in that case.
    private func appliedRules(for transaction: Transaction) -> [TransactionDetailModel.AppliedRule] {
        let tag = transaction.tagsAreUserSet ? nil : transaction.tags.first { $0.source == .rule }
        let typeID = transaction.kindRuleID
        var result: [TransactionDetailModel.AppliedRule] = []
        if let typeID {
            let rule = store.rules.first { $0.id == typeID }
            let label = tag?.ruleID == typeID ? "Applied rule" : "Type rule"
            result.append(.init(label: label, title: rule?.title ?? transaction.kindRuleTitle ?? "Deleted rule", rule: rule))
        }
        if let tag, typeID == nil || tag.ruleID != typeID {
            let rule = store.rules.first { $0.id == tag.ruleID }
            result.append(.init(label: "Tag rule", title: rule?.title ?? tag.ruleTitle ?? "Tagging rule", rule: rule))
        }
        return result
    }

    func detail(for id: TransactionID) -> TransactionDetailModel? {
        guard let transaction = store.transaction(id) else { return nil }
        let account = store.account(transaction.accountID)
        let tags = TagPillModel.pills(for: transaction, categories: store.categoryLookup)
        let description = transaction.originalDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let merchant = transaction.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let repeatsMerchant = description.caseInsensitiveCompare(merchant) == .orderedSame
        return TransactionDetailModel(
            id: transaction.id,
            merchant: transaction.merchant,
            amount: transaction.amount,
            currencyCode: transaction.currencyCode,
            isPending: transaction.isPending,
            dateText: Self.formattedDate(transaction.postedDate, now: now(), calendar: calendar, locale: locale),
            heading: "\(transaction.kind.title) transaction",
            kind: transaction.kind,
            tags: tags,
            accountID: transaction.accountID,
            accountName: account?.name ?? "Unknown account",
            accountMask: account?.mask,
            originalDescription: description.isEmpty || repeatsMerchant ? nil : description,
            notes: transaction.notes,
            appliedRules: appliedRules(for: transaction),
            splitwise: splitwiseDetail(for: transaction)
        )
    }

    // MARK: Splitwise

    private var isSplitwiseConnected: Bool { splitwise?.isConnected ?? false }

    /// Which path "Add to Splitwise" takes right now (manual when there is no controller, as in previews).
    var splitwiseAddMode: SplitwiseAddMode { splitwise?.addMode ?? .manual(.noKey) }

    func splitwiseDetail(for transaction: Transaction) -> SplitwiseDetail {
        guard store.account(transaction.accountID)?.provider != .financeKit else {
            return SplitwiseDetail(allowsSharing: false, note: "Apple Wallet transactions stay in AnyFinance and can't be shared with Splitwise.")
        }
        let connected = isSplitwiseConnected
        guard let link = store.splitwiseLink(for: transaction.id) else {
            // Plain no-key manual mode needs no explanation; a refused key or a restricted plan does.
            let reason = splitwiseAddMode.reason
            return SplitwiseDetail(isConnected: connected, note: reason == .noKey ? nil : reason?.explanation)
        }
        if link.isManual {
            return SplitwiseDetail(isLinked: true, isManual: true, isConnected: connected, summary: "Marked as added to Splitwise")
        }
        let share = AmountFormat.string(link.myOwedShare, kind: .balance, currencyCode: link.currencyCode, locale: locale)
        return SplitwiseDetail(
            isLinked: true, isConnected: connected,
            summary: "In Splitwise \u{00B7} your share \(share)",
            expenseURL: link.expenseURL,
            note: connected ? nil : "Splitwise is disconnected. Reconnect in Settings to add it again or remove it."
        )
    }

    /// Starts "Add to Splitwise" on whichever path applies: the API sheet when a working key is set, else the manual
    /// (copy & open) sheet. A manual link's "Add again" reopens the manual sheet. Returns nil for Wallet records,
    /// missing transactions, or an existing link without an explicit "Add again" choice.
    func beginSplitwiseAddSheet(_ id: TransactionID, confirmedAddAgain: Bool = false) -> SplitwiseAddSheet? {
        guard let transaction = store.transaction(id) else { return nil }
        guard store.account(transaction.accountID)?.provider != .financeKit else {
            splitwiseMessage = "Apple Wallet transactions can't be shared with Splitwise."
            return nil
        }
        let existing = store.splitwiseLink(for: id)
        if existing != nil, !confirmedAddAgain {
            splitwiseMessage = Self.alreadyInSplitwiseMessage
            return nil
        }
        let mode = splitwiseAddMode
        if existing?.isManual != true, mode == .api, let splitwise {
            return .api(makeAPISheet(transaction, controller: splitwise))
        }
        return .manual(SplitwiseManualSheetModel(
            transactionID: id, merchant: transaction.merchant, amount: transaction.amount,
            currencyCode: transaction.currencyCode, date: transaction.postedDate, reason: mode.reason,
            handoff: handoff, onMarked: manualMarked, now: now, locale: locale, calendar: calendar
        ))
    }

    /// The manual sheet that replaces a failed API sheet, carrying over what the user already typed.
    func manualSheet(carrying api: SplitwiseSheetModel, reason: SplitwiseAddMode.Reason) -> SplitwiseManualSheetModel {
        SplitwiseManualSheetModel(
            transactionID: api.transactionID, description: api.descriptionText, costText: api.costText,
            currencyCode: api.currencyCode, date: api.date, note: api.note, reason: reason,
            handoff: handoff, onMarked: manualMarked, now: now, locale: locale, calendar: calendar
        )
    }

    private var manualMarked: @MainActor (SplitwiseLink) -> Void { { [store] link in store.setSplitwiseLink(link) } }

    private static let alreadyInSplitwiseMessage = "This transaction is already in Splitwise. Choose Add again to add it a second time."

    private func makeAPISheet(_ transaction: Transaction, controller: SplitwiseController) -> SplitwiseSheetModel {
        SplitwiseSheetModel(
            transactionID: transaction.id, merchant: transaction.merchant, amount: transaction.amount,
            currencyCode: transaction.currencyCode, date: transaction.postedDate, controller: controller,
            recentLinks: Array(store.splitwiseLinks.values),
            onCreated: { [store] link in store.setSplitwiseLink(link) },
            now: now, locale: locale, calendar: calendar
        )
    }

    /// Opens the Splitwise app (or its App Store page when it isn't installed). Used by a manual link's detail.
    func openSplitwiseApp() {
        handoff.open(SplitwiseAppLink.openTarget(canOpenApp: handoff.canOpen(SplitwiseAppLink.appURL)))
    }

    /// Drops a manual link locally. No API call, nothing in Splitwise changes. Does nothing for an API link.
    func unmarkSplitwise(_ id: TransactionID) {
        guard let link = store.splitwiseLink(for: id), link.isManual else { return }
        store.clearSplitwiseLink(for: id)
    }

    /// Starts the API "Add to Splitwise" form. Refuses (nil, with a message) when Splitwise isn't connected, or when the
    /// transaction is already linked and the user hasn't explicitly chosen "Add again": never a silent second expense.
    func beginSplitwiseAdd(_ id: TransactionID, confirmedAddAgain: Bool = false) -> SplitwiseSheetModel? {
        guard let splitwise, splitwise.isConnected else {
            splitwiseMessage = SplitwiseError.notConnected.errorDescription
            return nil
        }
        guard let transaction = store.transaction(id) else { return nil }
        guard store.account(transaction.accountID)?.provider != .financeKit else {
            splitwiseMessage = "Apple Wallet transactions can't be shared with Splitwise."
            return nil
        }
        if store.splitwiseLink(for: id) != nil, !confirmedAddAgain {
            splitwiseMessage = "This transaction is already in Splitwise. Choose Add again to create a second expense."
            return nil
        }
        return makeAPISheet(transaction, controller: splitwise)
    }

    /// Deletes the Splitwise expense, then clears the local link. "Already deleted" still clears it. On any other
    /// failure the link stays (the expense may still exist) and a message explains.
    func removeFromSplitwise(_ id: TransactionID) async {
        // A manual link has no Splitwise expense: never attempt an API delete for it (use `unmarkSplitwise`).
        guard let link = store.splitwiseLink(for: id), !link.isManual, !isRemovingFromSplitwise else { return }
        guard let splitwise, splitwise.isConnected else {
            splitwiseMessage = SplitwiseError.notConnected.errorDescription
            return
        }
        isRemovingFromSplitwise = true
        defer { isRemovingFromSplitwise = false }
        do {
            _ = try await splitwise.deleteExpense(id: link.expenseID)
            store.clearSplitwiseLink(for: id)
        } catch {
            splitwiseMessage = splitwise.describe(error)
        }
    }

    // MARK: Tag picker

    /// A fresh picker for one transaction, starting from its current tags.
    func tagPicker(for id: TransactionID) -> TagPickerModel {
        TagPickerModel(
            selection: store.transaction(id)?.tagIDs ?? [],
            categories: store.categories
        )
    }

    func tagPickerRows(_ picker: TagPickerModel) -> [TagPickerRow] {
        picker.rows(categories: store.categories)
    }

    // MARK: Intents

    /// The user applies a tag SET (empty = No tags). This is the learning-loop input: merchant memory is updated from it.
    func ruleTitle(_ rule: CategorizationRule) -> String { rule.summary(in: store.accounts) }

    func setNotes(_ notes: String, for id: TransactionID) async throws { try await store.setNotes(notes, for: id) }

    /// Starts a date edit from the saved date; nil when the transaction is gone.
    func dateDraft(for id: TransactionID) -> TransactionDateDraft? {
        guard let transaction = store.transaction(id) else { return nil }
        return TransactionDateDraft(
            id: id, savedDate: transaction.postedDate, originalDate: transaction.bankDate,
            originalDateText: transaction.bankDate.map {
                Self.formattedDate($0, now: now(), calendar: calendar, locale: locale)
            },
            calendar: calendar, locale: locale
        )
    }

    func saveDate(_ draft: TransactionDateDraft) async throws {
        let latestOriginal = store.transaction(draft.id)?.originalDate
        try await store.setDateOverride(draft.dateOverride(latestOriginal: latestOriginal), for: draft.id)
    }

    func setTransactionKind(_ kind: TransactionKind, for id: TransactionID) async throws {
        try await store.setTransactionKind(kind, for: id)
    }

    func setTags(_ ids: [CategoryID], for id: TransactionID) { store.setTags(ids, for: id) }
    func clearFilter() { filter = .all }
    func openAccount(_ id: AccountID) { appState.openAccount(id) }

    /// Wide weekday and month, with the year only when it is not "this year", so the detail header
    /// fits a Duo inner detail column ("Friday, November 13" rather than "Friday, November 13, 2026").
    nonisolated static func formattedDate(_ date: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).month(.wide).day()
        if calendar.component(.year, from: date) != calendar.component(.year, from: now) {
            style = style.year()
        }
        return date.formatted(style)
    }
}
