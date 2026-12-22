import Foundation
import Observation

/// Global search sheet: accounts and transactions matching a query.
@MainActor
@Observable
final class SearchViewModel {
    private let store: FinanceStore
    private let appState: AppState
    private let now: () -> Date
    private let calendar: Calendar
    private let locale: Locale

    init(
        store: FinanceStore, appState: AppState,
        now: @escaping () -> Date = { Date() }, calendar: Calendar = .current, locale: Locale = .current
    ) {
        self.store = store
        self.appState = appState
        self.now = now
        self.calendar = calendar
        self.locale = locale
    }

    func trimmed(_ query: String) -> String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    func accountRows(matching query: String) -> [AccountRowModel] {
        let q = trimmed(query)
        guard !q.isEmpty else { return [] }
        return store.accounts.filter { $0.name.localizedStandardContains(q) }.map(AccountRowModel.init)
    }

    func transactionSections(matching query: String) -> [TransactionSection] {
        let q = trimmed(query)
        guard !q.isEmpty else { return [] }
        let categories = store.categoryLookup
        let accounts = store.accountNameLookup
        let matching = store.transactions.filter { transaction in
            TransactionsViewModel.matches(
                transaction, query: q,
                tagNames: TagPillModel.pills(for: transaction, categories: categories).map(\.name),
                accountName: accounts[transaction.accountID]
            )
        }
        return TransactionSectioner(titles: DateSectionTitle(now: now(), calendar: calendar, locale: locale)).sections(
            from: matching, categories: categories, accountNames: accounts,
            splitwiseLinked: store.splitwiseLinkedIDs
        )
    }

    func openTransaction(_ id: TransactionID) { appState.openTransaction(id) }
    func openAccount(_ id: AccountID) { appState.openAccount(id) }
}
