import Foundation

enum RuleValidationError: LocalizedError, Equatable {
    case emptyPattern, missingAction, missingTag, changedRules
    var errorDescription: String? {
        switch self {
        case .emptyPattern: "Choose an account or card, or enter a title to match."
        case .missingAction: "Choose a transaction type, tags, or both."
        case .missingTag: "One of the selected tags no longer exists."
        case .changedRules: "The rules changed while you were reordering. Please try again."
        }
    }
}
