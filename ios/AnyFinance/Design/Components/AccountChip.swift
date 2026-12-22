import SwiftUI

/// Keep the account and type chips visually equal, with a larger tap target.
extension View {
    func transactionChip() -> some View {
        font(AFFont.subhead.weight(.medium))
            .foregroundStyle(AFColor.inkPrimary)
            .padding(.horizontal, AFSpace.s8)
            .padding(.vertical, AFSpace.s4)
            .frame(minHeight: AFSpace.transactionChipHeight)
            .background(AFColor.bgInset, in: RoundedRectangle(cornerRadius: AFRadius.row))
            .frame(minHeight: AFSpace.rowMinHeight)
            .contentShape(Rectangle())
    }
}

/// An inline account name with its last digits kept together.
struct AccountChip: View {
    let name: String
    var mask: String?

    var body: some View {
        HStack(spacing: AFSpace.s8) {
            Circle()
                .frame(width: AFSpace.accountDot, height: AFSpace.accountDot)
                .accessibilityHidden(true)
            Text(name)
                .fixedSize(horizontal: false, vertical: true)
            if let mask, !mask.isEmpty {
                Text(mask)
                    .font(AFFont.amountSmall)
                    .foregroundStyle(AFColor.inkDetail)
                    .fixedSize()
            }
        }
        .transactionChip()
        .accessibilityElement(children: .combine)
    }
}

#Preview("Account chip") {
    AccountChip(name: "Everyday Checking", mask: "6717").padding()
}
