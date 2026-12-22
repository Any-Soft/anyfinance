import Foundation

/// Everything the model is told, in one place, so it can be revised when Apple updates the on-device model
/// (docs/ai-categorization.md, "Prompts"). Pure strings: no FoundationModels.
enum CategorizationPrompt {
    /// Bump when the wording changes in a way that could shift results.
    static let version = 2

    /// Developer-authored rules ONLY. Transaction text is untrusted and goes in the prompt, never here. Short,
    /// because instructions cost tokens on every batch.
    static let instructions = """
        You assign personal-finance tags to bank transactions. For each numbered transaction pick one to three \
        tags from the allowed list, most fitting first, and use more than one only when each clearly applies. \
        Pick none if no tag clearly fits. Never invent a tag. \
        Negative amounts are money spent, positive amounts are money received.
        """

    /// Free text from the bank is clipped and flattened to one line so it can't break the structure.
    static let maximumFieldLength = 60

    static func prompt(for batch: [CategorizationRequest]) -> String {
        var lines = ["Transactions:"]
        for (index, request) in batch.enumerated() {
            lines.append(line(index: index, request: request))
        }
        lines.append("Return one result per transaction, using its number as the index.")
        return lines.joined(separator: "\n")
    }

    static func line(index: Int, request: CategorizationRequest) -> String {
        let merchant = clip(request.merchant)
        let description = clip(request.rawDescription)
        var parts = ["\(index). merchant: \(merchant)"]
        if !description.isEmpty, description.caseInsensitiveCompare(merchant) != .orderedSame {
            parts.append("bank text: \(description)")
        }
        parts.append("amount: \(request.amount)")
        parts.append("account: \(request.accountType.singularTitle.lowercased())")
        return parts.joined(separator: " | ")
    }

    static func clip(_ text: String) -> String {
        let flat = text
            .components(separatedBy: .newlines).joined(separator: " ")
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard flat.count > maximumFieldLength else { return flat }
        return String(flat.prefix(maximumFieldLength))
    }

    /// Rough token estimate (the English rule of thumb is 3-4 characters per token; 3 is the conservative end).
    static func estimatedTokens(_ text: String) -> Int { text.count / 3 + 1 }
}

/// Splits requests into batches that fit a context window, by a conservative estimate rather than `tokenCount`
/// (which needs the live model). The categorizer still handles `contextSizeExceeded` by splitting, so this only
/// has to be roughly right.
enum CategorizationBatching {
    static let defaultMaximumBatch = 12
    static let longTagListMaximumBatch = 8
    static let longTagListThreshold = 30
    /// Tokens for the structured output of one result (index, up to three tags, confidence).
    static let outputTokensPerItem = 45
    /// Share of the window we are willing to plan to use; the rest is headroom.
    static let budgetShare = 0.6

    static func batches(
        _ requests: [CategorizationRequest], tagCount: Int, contextSize: Int
    ) -> [[CategorizationRequest]] {
        let maximum = tagCount > longTagListThreshold ? longTagListMaximumBatch : defaultMaximumBatch
        // Instructions plus the schema (every tag name appears in it).
        let fixed = CategorizationPrompt.estimatedTokens(CategorizationPrompt.instructions) + 60 + tagCount * 6
        let budget = Int(Double(max(contextSize, 1)) * budgetShare) - fixed

        var result: [[CategorizationRequest]] = []
        var current: [CategorizationRequest] = []
        var used = 0
        for request in requests {
            let cost = CategorizationPrompt.estimatedTokens(CategorizationPrompt.line(index: current.count, request: request))
                + outputTokensPerItem
            if !current.isEmpty, current.count >= maximum || used + cost > budget {
                result.append(current)
                current = []
                used = 0
            }
            current.append(request)
            used += cost
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}

/// Turns what the model returned into results, defensively. Guided generation already limits each tag to the
/// allowed names; this drops anything that still isn't (a tag not in the user's list, an index out of range) and
/// keeps at most three distinct tags per transaction.
enum CategorizationResponseParser {
    struct Row: Sendable, Hashable {
        var index: Int
        /// Tag names, most fitting first. Empty (or only "none") = nothing fits.
        var tags: [String]
        var confidence: Double

        init(index: Int, tags: [String], confidence: Double) {
            self.index = index
            self.tags = tags
            self.confidence = confidence
        }

        /// Single-tag spelling.
        init(index: Int, tag: String, confidence: Double) {
            self.init(index: index, tags: [tag], confidence: confidence)
        }
    }

    static let noneTag = "none"

    static func results(rows: [Row], batch: [CategorizationRequest], tags: [TagOption]) -> [CategorizationResult] {
        var byName: [String: CategoryID] = [:]
        for tag in tags {
            let key = tag.name.trimmingCharacters(in: .whitespaces).lowercased()
            if byName[key] == nil { byName[key] = tag.id }
        }
        var seen = Set<Int>()
        var output: [CategorizationResult] = []
        for row in rows {
            guard batch.indices.contains(row.index), seen.insert(row.index).inserted else { continue }
            let confidence = row.confidence.isFinite ? min(max(row.confidence, 0), 1) : 0
            let names = row.tags.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { $0 != noneTag }
            let ids = Transaction.unique(names.compactMap { byName[$0] })
            if names.isEmpty {
                // "None fits" (or an empty array).
                output.append(CategorizationResult(transactionID: batch[row.index].transactionID, categoryIDs: [], confidence: confidence))
            } else if !ids.isEmpty {
                output.append(CategorizationResult(transactionID: batch[row.index].transactionID, categoryIDs: ids, confidence: confidence))
            }
            // Names that are all unknown are not the user's tags: dropped.
        }
        return output
    }

    /// Tag names the model may choose from: unique, non-empty, and never "none" itself.
    static func allowedNames(_ tags: [TagOption]) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        for tag in tags {
            let name = tag.name.trimmingCharacters(in: .whitespaces)
            let key = name.lowercased()
            guard !name.isEmpty, key != noneTag, seen.insert(key).inserted else { continue }
            names.append(name)
        }
        return names
    }
}
