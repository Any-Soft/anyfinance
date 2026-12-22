import Foundation

/// Results and a safe, actionable failure reason; never includes transaction text or model prompts.
struct CategorizationBatchOutcome: Sendable {
    var results: [CategorizationResult] = []
    var issue: CategorizationIssue?
}
