import Foundation
import FoundationModels

/// On-device categorizer: Apple's general `SystemLanguageModel.default`, guided generation against a RUNTIME
/// schema built from the user's tags, so the model can only answer with one to three of them (or an empty array).
///
/// Hard rules (docs/ai-categorization.md):
/// - on-device only: no `PrivateCloudComputeLanguageModel`, no network;
/// - never `.contentTagging` (that use case extracts topics / actions / objects / emotions, not finance tags);
/// - instructions are developer-authored; transaction text only ever goes in the prompt;
/// - a fresh `LanguageModelSession` per batch (no accumulating context), one `respond` at a time (an actor plus a
///   gate, because a session throws `concurrentRequests` otherwise and `await` lets actor calls interleave);
/// - failures are soft: unavailable, refused, guardrail, timeout, assets missing -> the item stays uncategorized.
///
/// Compiled against iOS 27.2; real framework schema construction is covered by FoundationModelsSchemaTests.
/// Inline nested schemas must not also be registered as dependencies, which throws duplicateType before inference.
actor FoundationModelsCategorizer: TransactionCategorizer {
    /// Longest we will sleep for a rate limit, so a run never parks for minutes (and never holds a background task).
    static let maximumRateLimitWait: TimeInterval = 30
    private static let defaultRateLimitBackoff: TimeInterval = 5

    private var isBusy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init() {}

    // MARK: Availability

    var isAvailable: Bool {
        get async { Self.currentAvailability().isAvailable }
    }

    var unavailabilityNote: String? {
        get async { Self.currentAvailability().note }
    }

    static func currentAvailability() -> ModelAvailability {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(.deviceNotEligible):
            return .deviceNotEligible
        case .unavailable(.appleIntelligenceNotEnabled):
            return .appleIntelligenceNotEnabled
        case .unavailable(.modelNotReady):
            return .modelNotReady
        case .unavailable:
            return .unknown
        @unknown default:
            return .unknown
        }
    }

    // MARK: Prewarm

    /// Called before loading candidates, giving the model a moment to prepare for inference.
    /// Only a hint: the system may ignore it in the background or under load.
    func prewarm() async {
        let model = SystemLanguageModel.default
        guard case .available = model.availability else { return }
        LanguageModelSession(model: model, instructions: CategorizationPrompt.instructions).prewarm()
    }

    // MARK: Categorize

    func categorize(_ requests: [CategorizationRequest]) async -> [CategorizationResult] {
        await categorizeWithOutcome(requests).results
    }

    func categorizeWithOutcome(_ requests: [CategorizationRequest]) async -> CategorizationBatchOutcome {
        let model = SystemLanguageModel.default
        guard case .available = model.availability else { return .init(issue: .unavailable) }
        guard let tags = requests.first?.tags else { return .init() }
        let names = CategorizationResponseParser.allowedNames(tags)
        guard !names.isEmpty else { return .init() }

        await acquire()
        defer { release() }

        var run = RunState()
        var results: [CategorizationResult] = []
        let batches = CategorizationBatching.batches(requests, tagCount: names.count, contextSize: model.contextSize)
        for batch in batches {
            if run.stop || Task.isCancelled { break }
            results += await categorizeBatch(batch, tags: tags, names: names, model: model, run: &run, retriedTimeout: false, waitedForRateLimit: false)
        }
        return CategorizationBatchOutcome(results: results, issue: run.issue)
    }

    private struct RunState {
        /// Set when the run should give up (still rate limited after waiting, or cancelled).
        var stop = false
        var issue: CategorizationIssue?
    }

    private enum Failure {
        case contextSizeExceeded
        case rateLimited(resetDate: Date?)
        case timeout
        /// Refusal or guardrail: probably one bad item, so a bigger batch is split to isolate it.
        case itemRejected
        /// Everything else (assets unavailable, unsupported language / capability / guide, concurrent requests ...).
        case skip(CategorizationIssue)
    }

    private func categorizeBatch(
        _ batch: [CategorizationRequest], tags: [TagOption], names: [String], model: SystemLanguageModel,
        run: inout RunState, retriedTimeout: Bool, waitedForRateLimit: Bool
    ) async -> [CategorizationResult] {
        guard !batch.isEmpty, !run.stop, !Task.isCancelled else { return [] }
        do {
            return try await respond(to: batch, tags: tags, names: names, model: model)
        } catch {
            let failure = Self.classify(error)
            switch failure {
            case .contextSizeExceeded, .itemRejected:
                // New session, smaller batch. A single item that still fails is skipped.
                guard batch.count > 1 else { run.issue = .rejected; return [] }
                let middle = batch.count / 2
                let first = await categorizeBatch(
                    Array(batch[..<middle]), tags: tags, names: names, model: model, run: &run,
                    retriedTimeout: retriedTimeout, waitedForRateLimit: false)
                let second = await categorizeBatch(
                    Array(batch[middle...]), tags: tags, names: names, model: model, run: &run,
                    retriedTimeout: retriedTimeout, waitedForRateLimit: false)
                return first + second
            case .rateLimited(let resetDate):
                // Wait once (until the reset date, capped), retry this batch; if still limited, give up the run.
                guard !waitedForRateLimit else { run.stop = true; run.issue = .rateLimited; return [] }
                let wait = resetDate.map { $0.timeIntervalSinceNow } ?? Self.defaultRateLimitBackoff
                let seconds = min(max(wait, 1), Self.maximumRateLimitWait)
                do { try await Task.sleep(for: .seconds(seconds)) } catch { run.stop = true; return [] }
                return await categorizeBatch(
                    batch, tags: tags, names: names, model: model, run: &run,
                    retriedTimeout: retriedTimeout, waitedForRateLimit: true)
            case .timeout:
                guard !retriedTimeout else { run.issue = .timeout; return [] }
                return await categorizeBatch(
                    batch, tags: tags, names: names, model: model, run: &run,
                    retriedTimeout: true, waitedForRateLimit: waitedForRateLimit)
            case .skip(let issue):
                run.issue = issue
                return []
            }
        }
    }

    /// One `respond` on a brand-new session. Throws whatever the framework throws.
    private func respond(
        to batch: [CategorizationRequest], tags: [TagOption], names: [String], model: SystemLanguageModel
    ) async throws -> [CategorizationResult] {
        let schema = try Self.schema(tagNames: names, batchSize: batch.count)
        let session = LanguageModelSession(model: model, instructions: CategorizationPrompt.instructions)
        let response = try await session.respond(to: CategorizationPrompt.prompt(for: batch), schema: schema)

        let elements = try response.content.value([GeneratedContent].self, forProperty: Schema.results)
        var rows: [CategorizationResponseParser.Row] = []
        for element in elements {
            // A malformed element is skipped, not fatal.
            guard
                let index = try? element.value(Int.self, forProperty: Schema.index),
                let names = try? element.value([String].self, forProperty: Schema.tags)
            else { continue }
            let confidence = (try? element.value(Float.self, forProperty: Schema.confidence)).map(Double.init) ?? 0
            rows.append(.init(index: index, tags: names, confidence: confidence))
        }
        return CategorizationResponseParser.results(rows: rows, batch: batch, tags: tags)
    }

    // MARK: Schema

    private enum Schema {
        static let results = "results"
        static let index = "index"
        static let tags = "tags"
        static let confidence = "confidence"
    }

    /// `{ results: [ { index, tags: [0...3 tag names], confidence } ] }`, where each name is any-of the user's tags. An
    /// empty array means none fits, so there is no "none" choice to pick by mistake.
    static func schema(tagNames: [String], batchSize: Int) throws -> GenerationSchema {
        let tagSchema = DynamicGenerationSchema(
            name: "TagName",
            description: "One of the user's tags.",
            anyOf: tagNames
        )
        let itemSchema = DynamicGenerationSchema(
            name: "Categorization",
            description: "A tag assignment for one numbered transaction.",
            properties: [
                DynamicGenerationSchema.Property(
                    name: Schema.index,
                    description: "The transaction's number from the prompt.",
                    schema: DynamicGenerationSchema(type: Int.self, guides: [.range(0...max(batchSize - 1, 0))])
                ),
                DynamicGenerationSchema.Property(
                    name: Schema.tags,
                    description: "One to three tag names, most fitting first; empty if none fits.",
                    schema: DynamicGenerationSchema(
                        arrayOf: tagSchema, minimumElements: 0, maximumElements: CategorizationResult.maximumTags
                    )
                ),
                DynamicGenerationSchema.Property(
                    name: Schema.confidence,
                    description: "Confidence from 0 to 1.",
                    schema: DynamicGenerationSchema(type: Float.self, guides: [.range(0.0...1.0)])
                ),
            ]
        )
        let rootSchema = DynamicGenerationSchema(
            name: "CategorizationBatch",
            description: "One result per transaction.",
            properties: [
                DynamicGenerationSchema.Property(
                    name: Schema.results,
                    description: "The results, at most one per transaction.",
                    schema: DynamicGenerationSchema(arrayOf: itemSchema, maximumElements: batchSize)
                )
            ]
        )
        // Both types are embedded in the root. Registering them again as dependencies throws duplicateType.
        return try GenerationSchema(root: rootSchema, dependencies: [])
    }

    // MARK: Errors

    /// iOS 27 error model: `LanguageModelError` (`@nonexhaustive`, hence the `default`), plus
    /// `SystemLanguageModel.Error` and `LanguageModelSession.Error`. The iOS 26 `GenerationError` is deprecated and
    /// deliberately not used.
    private static func classify(_ error: Error) -> Failure {
        if error is GenerationSchema.SchemaError { return .skip(.schema) }
        if let error = error as? LanguageModelError {
            switch error {
            case .contextSizeExceeded:
                return .contextSizeExceeded
            case .rateLimited(let limit):
                let reset: Date? = limit.resetDate
                return .rateLimited(resetDate: reset)
            case .timeout:
                return .timeout
            case .refusal, .guardrailViolation:
                return .itemRejected
            case .unsupportedGenerationGuide:
                return .skip(.schema)
            default:
                return .skip(.generation)
            }
        }
        return .skip(.generation)
    }

    // MARK: Serialization

    private func acquire() async {
        if !isBusy {
            isBusy = true
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty {
            isBusy = false
        } else {
            waiters.removeFirst().resume()   // hand the gate straight to the next caller
        }
    }
}
