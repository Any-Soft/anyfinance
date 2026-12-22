import SwiftUI

struct RuleRow: View {
    let rule: CategorizationRule
    let tags: [Category]
    let accounts: [Account]

    var body: some View {
        VStack(alignment: .leading, spacing: AFSpace.s4) {
            Text(rule.summary(in: accounts))
                .font(AFFont.headline)
                .foregroundStyle(AFColor.inkPrimary)
            if !rule.pattern.isEmpty && !rule.accountIDs.isEmpty {
                Text(rule.accountIDs.map { id in accounts.first { $0.simplefinId == id }?.name ?? "Unavailable account" }.joined(separator: ", "))
                    .font(AFFont.footnote)
                    .foregroundStyle(AFColor.inkSecondary)
            }
            if let kind = rule.kind {
                Text("Set type to \(kind.title)")
                    .font(AFFont.callout)
                    .foregroundStyle(AFColor.inkSecondary)
            }
            if !tags.isEmpty {
                TagFlow(tags: tags.map(TagPillModel.init(category:)))
            }
        }
        .padding(.vertical, AFSpace.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
