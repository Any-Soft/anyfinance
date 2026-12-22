import Foundation

/// What a pipeline run did. Plain values, so the controller and tests can read it.
struct CategorizationOutcome: Equatable, Sendable {
    /// Eligible transactions claimed/snapshotted at the start.
    var candidates = 0
    var appliedFromAI = 0
    /// The model step actually executed (toggle on, model available, there was something left to ask about).
    var aiRan = false
    /// The toggle was on but the categorizer reported itself unavailable.
    var aiUnavailable = false
    /// Claimed/snapshotted transactions that did not receive a valid update.
    var remaining = 0
    var issue: CategorizationIssue?

    var applied: Int { appliedFromAI }
}

/// Automatic runs claim only new imports. Explicit bulk runs may replace existing tags but always skip rules.
/// Snapshot and revision checks ensure edits made during inference win over the result.
struct CategorizationPipeline: Sendable {
    /// Transactions per `categorize` call. Small enough for visible progress and for results to be saved as we go;
    /// the categorizer batches again to fit the model's context window.
    static let chunkSize = 24
    /// Results below this confidence are ignored: better uncategorized than a wrong suggestion.
    static let minimumConfidence = 0.3

    let store: any CategorizationStore
    let categorizer: any TransactionCategorizer

    typealias Progress = @Sendable (_ done: Int, _ total: Int) async -> Void

    /// The full run. `maxAIRows` bounds the model step (background refresh passes a small number).
    func run(useAI: Bool, scope: CategorizationScope = .newTransactions, maxAIRows: Int? = nil, progress: Progress? = nil) async -> CategorizationOutcome {
        var outcome = CategorizationOutcome()
        var aiReady = false
        if useAI {
            aiReady = await categorizer.isAvailable
            outcome.aiUnavailable = !aiReady
        }
        let untagged: [CategorizationRow]
        do { untagged = try await store.takeCategorizationRows(scope: scope, limit: aiReady ? maxAIRows : nil) }
        catch { outcome.issue = .storage; return outcome }
        outcome.candidates = untagged.count
        outcome.remaining = untagged.count
        guard aiReady, !untagged.isEmpty, !Task.isCancelled else { return outcome }
        let tags: [TagOption]
        do { tags = try await store.tagOptions() }
        catch { outcome.issue = .storage; return outcome }
        guard !tags.isEmpty else { return outcome }
        await categorizer.prewarm()
        outcome.aiRan = true
        let ai = await aiStep(rows: untagged, tags: tags, scope: scope, progress: progress)
        outcome.appliedFromAI = ai.applied
        outcome.issue = ai.issue
        outcome.remaining = max(untagged.count - outcome.appliedFromAI, 0)
        return outcome
    }

    // MARK: AI

    private func aiStep(rows: [CategorizationRow], tags: [TagOption], scope: CategorizationScope, progress: Progress?) async -> (applied: Int, issue: CategorizationIssue?) {
        // Ask once per merchant, then give every row of that merchant the answer: fewer model calls and one
        // consistent tag per merchant. Rows with no key are asked about individually.
        var order: [String] = []
        var groups: [String: [CategorizationRow]] = [:]
        for row in rows {
            let key = row.normalizedMerchant.isEmpty ? "id:\(row.id.rawValue)" : row.normalizedMerchant
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(row)
        }

        let chosen = order.compactMap { groups[$0] }
        let total = rows.count
        guard total > 0 else { return (0, nil) }

        let validTags = Set(tags.map(\.id))
        var done = 0
        var applied = 0
        var issue: CategorizationIssue?
        await progress?(0, total)

        var start = 0
        while start < chosen.count {
            if Task.isCancelled { break }
            let chunk = Array(chosen[start ..< min(start + Self.chunkSize, chosen.count)])
            start += chunk.count

            var byRepresentative: [TransactionID: [CategorizationRow]] = [:]
            let requests: [CategorizationRequest] = chunk.compactMap { group in
                guard let representative = group.first else { return nil }
                byRepresentative[representative.id] = group
                return CategorizationRequest(
                    transactionID: representative.id,
                    merchant: representative.merchant,
                    normalizedMerchant: representative.normalizedMerchant,
                    rawDescription: representative.originalDescription,
                    amount: representative.amount,
                    accountType: representative.accountType,
                    tags: tags
                )
            }

            let batch = await categorizer.categorizeWithOutcome(requests)
            if let failure = batch.issue { issue = failure }
            var updates: [CategorizationUpdate] = []
            for result in batch.results {
                let chosen = result.categoryIDs.filter { validTags.contains($0) }
                guard !chosen.isEmpty, result.confidence >= Self.minimumConfidence,
                    let group = byRepresentative[result.transactionID]
                else { continue }
                for row in group {
                    var update = CategorizationUpdate(id: row.id, categoryIDs: chosen, source: .suggestion)
                    update.expected = row
                    update.replacesExisting = scope == .allWithoutRules
                    updates.append(update)
                }
            }
            if !updates.isEmpty {
                do { applied += try await store.applyCategorizations(updates) }
                catch { issue = .storage; break }
            }

            done += chunk.reduce(0) { $0 + $1.count }
            await progress?(done, total)
        }
        return (applied, issue)
    }
}
