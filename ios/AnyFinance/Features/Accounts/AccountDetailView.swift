import SwiftUI

/// Account detail: balance, key facts, credit utilization meter, recent transactions (caps date headers).
/// Everything shown comes from `AccountDetailModel`.
struct AccountDetailView: View {
    let id: AccountID

    @Environment(AccountsViewModel.self) private var viewModel

    var body: some View {
        if let detail = viewModel.detail(for: id) {
            content(detail)
        } else {
            EmptyStateView(
                title: "Account not found",
                systemImage: Destination.accounts.symbol,
                message: "It may have been removed by a sync."
            )
        }
    }

    private func content(_ detail: AccountDetailModel) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: AFSpace.s4) {
                    if let original = detail.originalName {
                        Text("Originally \(original)")
                            .font(AFFont.footnote)
                            .foregroundStyle(AFColor.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(detail.subtitle)
                        .font(AFFont.footnote)
                        .foregroundStyle(AFColor.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    AmountText(
                        amount: detail.balance, kind: .balance, size: .hero,
                        currencyCode: detail.currencyCode, fractionDigits: 2
                    )
                    Text(detail.updatedText)
                        .font(AFFont.footnote)
                        .foregroundStyle(AFColor.inkSecondary)
                    if detail.isHidden {
                        Label("Hidden account", systemImage: AFSymbol.hide)
                            .font(AFFont.footnote)
                            .foregroundStyle(AFColor.inkSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .afTransactionRow()
            }

            Section {
                if let available = detail.available {
                    LabeledContent("Available") {
                        AmountText(amount: available, kind: .balance, currencyCode: detail.currencyCode)
                    }
                    .afPlainRow()
                }
                if let limit = detail.creditLimit {
                    LabeledContent("Credit limit") {
                        AmountText(amount: limit, kind: .balance, currencyCode: detail.currencyCode)
                    }
                    .afPlainRow()
                }
                if let utilization = detail.utilization, let text = detail.utilizationText {
                    VStack(alignment: .leading, spacing: AFSpace.s8) {
                        LabeledContent("Utilization") {
                            Text(text).font(AFFont.amount)
                        }
                        UtilizationMeter(fraction: utilization)
                    }
                    .afPlainRow()
                }
                LabeledContent("Type") {
                    Text(detail.typeTitle)
                }
                .afPlainRow()
            } header: {
                SectionHeader("Details")
                    .afContentInsets()
            }

            if detail.recent.isEmpty {
                Section {
                    Text(detail.isHidden ? "Transactions are hidden" : "No recent transactions")
                        .font(AFFont.callout)
                        .foregroundStyle(AFColor.inkSecondary)
                        .afPlainRow()
                } header: {
                    SectionHeader("Recent transactions")
                        .afContentInsets()
                }
            } else {
                Section {
                    ForEach(detail.recent) { section in
                        CapsHeader(section.title)
                            .afTransactionDateRow()
                        ForEach(section.rows) { row in
                            TransactionItem(row: row)
                                .afTransactionRow()
                        }
                    }
                }
            }
        }
        .font(AFFont.body)
        .afPlainList()
        .environment(\.defaultMinListRowHeight, 0)
        .afPinnedPageTitle(detail.name)
        // Title and symbol both, so the iPhone Duo vertical bar shows it. The compact shell hides the root bar but a
        // pushed detail keeps its own.
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    viewModel.openSettings(detail.id)
                } label: {
                    Label("Account settings", systemImage: AFSymbol.accountSettings)
                }
            }
        }
    }
}

/// Monochrome credit-utilization meter (a meter, not a colored dot; design-spec §6.3).
private struct UtilizationMeter: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(AFColor.paceTrack)
                Capsule()
                    .fill(AFColor.chart)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}
