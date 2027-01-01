import Foundation
import SwiftData

/// The SwiftData schema lives in the app target. The App uses the default on-disk container; tests and
/// previews inject an in-memory one.
enum AppSchema {
    static let models: [any PersistentModel.Type] = [
        InstitutionRecord.self,
        AccountRecord.self,
        BalanceSnapshotRecord.self,
        TransactionRecord.self,
        TransactionDeletionRecord.self,
        CategoryRecord.self,
        RuleRecord.self,
        SyncStateRecord.self,
        PlaidItemRecord.self,
        MerchantMemoryRecord.self,
        TransactionTagRecord.self,
        TagGroupRecord.self,
        SplitwiseLinkRecord.self,
        WalletStateRecord.self,
        BudgetRecord.self,
    ]

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(models)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
