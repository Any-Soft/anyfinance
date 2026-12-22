import SwiftUI

struct TransactionRowModel: Identifiable, Hashable, Sendable {
    let id: TransactionID
    var merchant: String
    var accountName: String?
    var tags: [TagPillModel]
    var amount: Decimal
    var currencyCode: String
    var isPending: Bool
    var amountKind: AmountKind = .transaction
    var isInSplitwise = false

    var tag: TagPillModel { tags.first ?? .uncategorized }
}

/// One compact row everywhere. Merchant text never shrinks; accessibility sizes use a larger stacked layout.
struct TransactionRow: View {
    enum Layout { case compact, inline, automatic }

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var merchantSize = AFFont.transactionTextSize

    @ScaledMetric(relativeTo: .body) private var merchantWidth = AFSpace.paymentMerchantWidth
    @ScaledMetric(relativeTo: .footnote) private var dateWidth = AFSpace.paymentDateWidth

    let model: TransactionRowModel
    var layout: Layout = .automatic
    var dateLabel: String?
    var isEstimate = false
    var isRecurring = false
    var onEditTags: (() -> Void)?

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize || (dateLabel != nil && dynamicTypeSize >= .xxLarge) {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    line(.full)
                    line(.compact)
                    line(.countOnly)
                }
            }
        }
        .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? AFSpace.s4 : 0)
        .frame(minHeight: rowHeight)
        .accessibilityElement(children: onEditTags == nil ? .combine : .contain)
    }

    private var showsAccount: Bool { layout == .inline || (layout == .automatic && sizeClass != .compact) }

    private var rowHeight: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? AFSpace.rowMinHeight : AFSpace.transactionRowHeight
    }

    private func line(_ density: TagPillLayout.Density) -> some View {
        HStack(spacing: AFSpace.s8) {
            HStack(spacing: AFSpace.s8) {
                if let dateLabel {
                    merchant.frame(minWidth: merchantWidth, alignment: .leading)
                    Text(dateLabel)
                        .font(AFFont.footnote)
                        .foregroundStyle(AFColor.inkDetail)
                        .fixedSize()
                        .frame(minWidth: dateWidth, alignment: .leading)
                } else {
                    merchant
                }
                if showsAccount { account }
            }
            .frame(maxWidth: dateLabel == nil ? nil : .infinity, alignment: .leading)
            if dateLabel == nil { Spacer(minLength: 0) }
            tags(density)
            amount
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: AFSpace.s4) {
            HStack(alignment: .firstTextBaseline, spacing: AFSpace.s8) {
                merchant
                Spacer(minLength: 0)
                amount
            }
            HStack(spacing: AFSpace.s8) {
                if let dateLabel { Text(dateLabel).font(AFFont.footnote) }
                tags(.compact)
                account
                Spacer(minLength: 0)
            }
        }
    }

    private var merchant: some View {
        Text(model.merchant)
            .font(.system(size: merchantSize, weight: .semibold))
            .foregroundStyle(AFColor.inkPrimary)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .layoutPriority(1)
    }

    @ViewBuilder private var account: some View {
        if let name = model.accountName {
            Text(name)
                .font(dateLabel == nil ? AFFont.footnote : AFFont.caption.weight(.regular))
                .minimumScaleFactor(dateLabel == nil ? 1 : 0.9)
                .foregroundStyle(AFColor.inkSecondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder private func tags(_ density: TagPillLayout.Density) -> some View {
        if !model.tags.isEmpty, let onEditTags {
            Button(action: onEditTags) {
                TagCluster(tags: model.tags, density: density)
                    .frame(minHeight: rowHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Edit tags for \(model.merchant)")
            .accessibilityValue(model.tags.map(\.name).formatted())
            .accessibilityIdentifier("transaction-tags-\(model.id.rawValue)")
        } else if !model.tags.isEmpty {
            TagCluster(tags: model.tags, density: density)
        }
    }

    private var amount: some View {
        HStack(spacing: AFSpace.s4) {
            if model.isInSplitwise { SplitwiseMarker() }
            if isRecurring {
                Image(systemName: AFSymbol.recurring)
                    .font(AFFont.caption)
                    .foregroundStyle(AFColor.inkSecondary)
                    .fixedSize()
                    .accessibilityLabel("Recurring payment")
                    .accessibilityIdentifier("recurring-marker-\(model.id.rawValue)")
            }
            HStack(spacing: 0) {
                if isEstimate {
                    Text("≈").font(AFFont.amount).accessibilityLabel("Estimated")
                }
                AmountText(amount: model.amount, kind: model.amountKind, size: .regular,
                           currencyCode: model.currencyCode, isMuted: model.isPending)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }
}

struct SplitwiseMarker: View {
    var body: some View {
        Image(systemName: AFSymbol.splitwise)
            .font(AFFont.caption)
            .foregroundStyle(AFColor.inkSecondary)
            .fixedSize()
            .accessibilityLabel("In Splitwise")
    }
}

struct PendingLabel: View {
    var body: some View {
        Label("Pending", systemImage: AFSymbol.pending)
            .font(AFFont.caption)
            .foregroundStyle(AFColor.inkSecondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }
}

#Preview("Transaction rows") {
    List(PreviewData.rows.prefix(6)) { row in
        TransactionRow(model: row, onEditTags: {})
    }
}
