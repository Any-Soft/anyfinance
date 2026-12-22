import Foundation

// The seam between the pipeline and whatever assigns tags automatically. Pure value types in, value types out:
// no SwiftData, no SwiftUI, no FoundationModels. `FoundationModelsCategorizer` is the real conformer; tests inject
// a mock, and demo / previews / "AI off" use `UnavailableCategorizer`.

/// One of the user's own tags. The categorizer may only ever choose from these (never invent one).
struct TagOption: Sendable, Hashable {
    var id: CategoryID
    var name: String
}

struct CategorizationRequest: Sendable, Hashable {
    var transactionID: TransactionID
    /// Display / cleaned merchant.
    var merchant: String
    /// `MerchantNameNormalizer` key (extra signal for the model).
    var normalizedMerchant: String
    var rawDescription: String
    /// Signed: negative = money out, positive = money in (the app-wide convention).
    var amount: Decimal
    var accountType: AccountType
    /// The user's current tags. Identical across a batch.
    var tags: [TagOption]
}

struct CategorizationResult: Sendable, Hashable {
    /// The most tags the model may suggest for one transaction.
    static let maximumTags = 3

    var transactionID: TransactionID
    /// One to three of the user's tags. Empty = "none fits": leave the transaction untagged.
    var categoryIDs: [CategoryID]
    /// 0...1, for the whole set.
    var confidence: Double

    init(transactionID: TransactionID, categoryIDs: [CategoryID], confidence: Double) {
        self.transactionID = transactionID
        self.categoryIDs = Array(Transaction.unique(categoryIDs).prefix(Self.maximumTags))
        self.confidence = confidence
    }

    /// Single-tag spelling (`nil` = none fits).
    init(transactionID: TransactionID, categoryID: CategoryID?, confidence: Double) {
        self.init(transactionID: transactionID, categoryIDs: categoryID.map { [$0] } ?? [], confidence: confidence)
    }

    var categoryID: CategoryID? { categoryIDs.first }
}

protocol TransactionCategorizer: Sendable {
    /// Whether the implementation can run right now.
    var isAvailable: Bool { get async }
    /// Plain-language reason for Settings when unavailable; `nil` when available.
    var unavailabilityNote: String? { get async }
    /// Loads model assets ahead of a run. Call only when real work follows in about a second or more. Best effort.
    func prewarm() async
    /// Categorizes a batch. Never throws: a failing item or batch is simply absent from the result, so one bad
    /// item cannot sink the pipeline.
    func categorize(_ requests: [CategorizationRequest]) async -> [CategorizationResult]
    /// Preserves recoverable failures so a failed run isn't mistaken for successful "no tags" output.
    func categorizeWithOutcome(_ requests: [CategorizationRequest]) async -> CategorizationBatchOutcome
}

extension TransactionCategorizer {
    func prewarm() async {}
    func categorizeWithOutcome(_ requests: [CategorizationRequest]) async -> CategorizationBatchOutcome {
        CategorizationBatchOutcome(results: await categorize(requests))
    }
}

/// Always unavailable, always empty. Used when the model is missing, in demo and previews, and as the safe default.
struct UnavailableCategorizer: TransactionCategorizer {
    var note: String = "AI categorization isn't available in this build."

    var isAvailable: Bool { get async { false } }
    var unavailabilityNote: String? { get async { note } }
    func categorize(_ requests: [CategorizationRequest]) async -> [CategorizationResult] { [] }
}

/// Why the on-device model can't run, independent of FoundationModels so the wording is testable.
enum ModelAvailability: Hashable, Sendable {
    case available
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady
    case unknown

    var isAvailable: Bool { self == .available }

    /// Settings copy. Never blames the user; never claims the Simulator can run the model.
    var note: String? {
        switch self {
        case .available:
            nil
        case .deviceNotEligible:
            "This device doesn't support Apple Intelligence, so tags can't be suggested here. The iOS Simulator is usually not supported either. Your manual tags and saved rules still work."
        case .appleIntelligenceNotEnabled:
            "Apple Intelligence isn't turned on for this device. Your manual tags and saved rules still work."
        case .modelNotReady:
            "The on-device model isn't ready yet. It may still be downloading. Try again in a little while."
        case .unknown:
            "The on-device model isn't available right now. Your manual tags and saved rules still work."
        }
    }
}
