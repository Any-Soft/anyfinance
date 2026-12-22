import SwiftUI

/// What an account row draws, ready to render. Built by `AccountRowModel.init(account:)` in `Features/Shared`.
struct AccountRowModel: Identifiable, Hashable, Sendable {
    let id: AccountID
    var name: String
    /// "Harbor Bank · Depository".
    var subtitle: String
    var monogram: String
    /// Excluded from net worth (listed under Hidden); the balance is drawn muted.
    var isHidden = false
    var balance: Decimal
    var currencyCode: String
    /// "52% used" for credit cards with a limit.
    var utilizationText: String?
}

/// The one account row. `.list` (Accounts overview, search): monogram, name, subtitle, balance.
/// `.sidebar` (dark sidebar, "MY ACCOUNTS"): a monochrome dot, the name, the balance.
struct AccountRow: View {
    enum Style: Hashable {
        case list
        case sidebar
    }

    let model: AccountRowModel
    var style: Style = .list

    @ScaledMetric(relativeTo: .body) private var monogramSize: CGFloat = 36

    var body: some View {
        switch style {
        case .list: listBody
        case .sidebar: sidebarBody
        }
    }

    private var listBody: some View {
        ViewThatFits(in: .horizontal) {
            wideListBody
            VStack(alignment: .leading, spacing: AFSpace.s8) {
                Text(model.name)
                    .font(AFFont.headline)
                    .foregroundStyle(AFColor.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(model.subtitle)
                    .font(AFFont.footnote)
                    .foregroundStyle(AFColor.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    AmountText(amount: model.balance, kind: .balance, size: .regular, currencyCode: model.currencyCode, isMuted: model.isHidden)
                    Spacer(minLength: AFSpace.s4)
                    if let utilizationText = model.utilizationText {
                        Text(utilizationText)
                            .font(AFFont.footnote)
                            .foregroundStyle(AFColor.inkSecondary)
                    }
                }
            }
        }
        .padding(.vertical, AFSpace.s4)
        .accessibilityElement(children: .combine)
    }

    private var wideListBody: some View {
        HStack(spacing: AFSpace.s12) {
            Text(model.monogram)
                .font(AFFont.headline)
                .foregroundStyle(AFColor.inkPrimary)
                .frame(width: monogramSize, height: monogramSize)
                .background(AFColor.bgInset, in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: AFSpace.s4) {
                Text(model.name)
                    .font(AFFont.headline)
                    .foregroundStyle(AFColor.inkPrimary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(model.subtitle)
                    .font(AFFont.footnote)
                    .foregroundStyle(AFColor.inkSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: AFSpace.s8)

            VStack(alignment: .trailing, spacing: AFSpace.s4) {
                AmountText(amount: model.balance, kind: .balance, size: .regular, currencyCode: model.currencyCode, isMuted: model.isHidden)
                if let utilizationText = model.utilizationText {
                    Text(utilizationText)
                        .font(AFFont.footnote)
                        .foregroundStyle(AFColor.inkSecondary)
                }
            }
        }
    }

    private var sidebarBody: some View {
        ViewThatFits(in: .horizontal) {
            wideSidebarBody
            VStack(alignment: .leading, spacing: AFSpace.s4) {
                Text(model.name)
                    .font(AFFont.callout)
                    .foregroundStyle(AFColor.sidebarInk)
                    .fixedSize(horizontal: false, vertical: true)
                sidebarBalance
            }
            .padding(.vertical, AFSpace.s4)
        }
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }

    private var wideSidebarBody: some View {
        HStack(spacing: AFSpace.s8) {
            Circle()
                .fill(AFColor.sidebarInk)
                .frame(width: AFSpace.accountDot, height: AFSpace.accountDot)
                .accessibilityHidden(true)
            Text(model.name)
                .font(AFFont.callout)
                .foregroundStyle(AFColor.sidebarInk)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: AFSpace.s8)
            sidebarBalance
        }
    }

    private var sidebarBalance: some View {
        Text(verbatim: AmountFormat.string(model.balance, kind: .balance, currencyCode: model.currencyCode, fractionDigits: 0))
            .font(AFFont.amountSmall)
            .foregroundStyle(AFColor.sidebarInkSecondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }
}

#Preview("Account rows") {
    VStack(spacing: AFSpace.s16) {
        List(PreviewData.accountRows) { AccountRow(model: $0) }
        VStack {
            ForEach(PreviewData.accountRows) { AccountRow(model: $0, style: .sidebar) }
        }
        .padding()
        .background(AFColor.sidebarBg)
    }
}
