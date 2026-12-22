import Foundation

struct RuleEditorTarget: Identifiable {
    let id = UUID()
    let rule: CategorizationRule?
    let draft: RuleDraft

    init(rule: CategorizationRule? = nil) {
        self.rule = rule
        draft = RuleDraft(rule: rule)
    }

    init(draft: RuleDraft) {
        rule = nil
        self.draft = draft
    }
}
