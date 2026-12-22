import Foundation

/// Preview fixtures (also usable from tests). They go through the SAME `MockData` the demo mode and `MockFinanceRepository` use (fictional
/// Harbor Bank, Summit Credit, Blue Bottle, ...), never one-off fake structs, so a preview shows what the app shows.
@MainActor
enum PreviewData {
    static let snapshot = MockData.snapshot()

    /// A loaded store (no async hop), ready for view-model-backed previews.
    static func store() -> FinanceStore { FinanceStore(snapshot: snapshot) }

    static func sync() -> SyncController { SyncController(service: DeferredSyncService()) }

    static var rows: [TransactionRowModel] {
        let categories = Dictionary(snapshot.categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let accounts = Dictionary(snapshot.accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let linked = Set(snapshot.splitwiseLinks.map(\.transactionID))
        return snapshot.transactions
            .sorted { $0.postedDate > $1.postedDate }
            .map {
                TransactionRowModel($0, categories: categories, accountName: accounts[$0.accountID], isInSplitwise: linked.contains($0.id))
            }
    }

    static var accountRows: [AccountRowModel] { snapshot.accounts.map(AccountRowModel.init) }
}
