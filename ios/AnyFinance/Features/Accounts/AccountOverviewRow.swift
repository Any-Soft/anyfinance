import SwiftUI

/// Names and balances stay aligned without the extra inset-card and monogram columns.
struct AccountOverviewRow: View {
    let model: AccountRowModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AFSpace.s4))
            : AnyLayout(HStackLayout(alignment: .top, spacing: AFSpace.s12))
        layout {
            VStack(alignment: .leading, spacing: AFSpace.s4) {
                Text(model.name)
                    .font(AFFont.headline)
                    .foregroundStyle(AFColor.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(model.subtitle)
                    .font(AFFont.footnote)
                    .foregroundStyle(AFColor.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: AFSpace.s4) {
                AmountText(amount: model.balance, kind: .balance, size: .regular,
                           currencyCode: model.currencyCode, isMuted: model.isHidden)
                    .fixedSize()
                if let utilization = model.utilizationText {
                    Text(utilization)
                        .font(AFFont.footnote)
                        .foregroundStyle(AFColor.inkSecondary)
                }
            }
        }
        .padding(.vertical, AFSpace.s8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
