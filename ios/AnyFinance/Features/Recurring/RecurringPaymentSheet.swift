import SwiftUI

struct RecurringPaymentSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @State private var editing = false
    @State private var selectedCharge: TransactionID?
    let payment: RecurringPayment

    private var series: RecurringSeries { payment.series }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    summary
                    accountAndSchedule.padding(.top, AFSpace.s4)
                    if !payment.row.tags.isEmpty {
                        VStack(alignment: .leading, spacing: AFSpace.s4) {
                            Text("Tags")
                                .font(AFFont.link)
                                .foregroundStyle(AFColor.inkDetail)
                            TagFlow(tags: payment.row.tags)
                        }
                        .padding(.top, AFSpace.s8)
                    }
                    history.padding(.top, AFSpace.s16)
                }
                .frame(maxWidth: AFLayout.readingMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .scenePadding(.horizontal)
                .padding(.top, verticalEdge == nil ? AFSpace.s8 : AFSpace.s24)
                .padding(.bottom, AFSpace.s12)
            }
            .ignoresSafeArea(.container, edges: verticalEdge == nil ? [] : .top)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: AFSymbol.close) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit schedule", systemImage: AFSymbol.edit) { editing = true }
                        .accessibilityIdentifier("edit-recurring-schedule")
                }
                ToolbarItem(placement: .primaryAction) {
                    StopTrackingButton(series: series) { dismiss() }
                        .accessibilityIdentifier("stop-recurring-schedule")
                }
            }
            .sheet(item: $selectedCharge) { TransactionDetailSheet(id: $0) }
            .sheet(isPresented: $editing) {
                PaymentScheduleEditor(series: series) { dismiss() }
            }
        }
        .afSheetHorizontalBars()
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationBackground(AFColor.bgCanvas)
        .presentationDragIndicator(.visible)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: AFSpace.s4) {
            HStack(alignment: .firstTextBaseline, spacing: AFSpace.s8) {
                Label(payment.fullDateLabel, systemImage: AFSymbol.calendar)
                    .font(AFFont.subhead.weight(.regular))
                    .fixedSize(horizontal: false, vertical: true)
                Text(payment.isEstimated ? "· Estimated" : "· Expected").font(AFFont.footnote)
            }
            .foregroundStyle(AFColor.inkDetail)
            HStack(alignment: .firstTextBaseline, spacing: AFSpace.s8) {
                Text(series.name)
                    .font(AFFont.title2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                AmountText(amount: payment.amount, kind: .balance, size: .title,
                           currencyCode: series.key.currency, isMuted: true)
                    .layoutPriority(1)
            }
        }
    }

    private var accountAndSchedule: some View {
        let account = Button {
            dismiss()
            appState.openAccount(series.key.account)
        } label: {
            AccountChip(name: series.accountName)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens account details")
        let frequency = Button {
            editing = true
        } label: {
            HStack(spacing: AFSpace.s4) {
                Text(series.schedule.frequency.rawValue)
                Image(systemName: AFSymbol.expand).font(AFFont.caption)
            }
            .transactionChip()
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edit schedule")

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: AFSpace.s8) {
                account
                Spacer(minLength: 0)
                frequency
            }
            VStack(alignment: .leading, spacing: AFSpace.s4) {
                account
                frequency
            }
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: AFSpace.s4) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recent payments").font(AFFont.subhead)
                Spacer(minLength: 0)
                if payment.isEstimated {
                    Text(payment.averageLabel)
                        .font(AFFont.caption)
                        .foregroundStyle(AFColor.inkDetail)
                }
            }
            ForEach(series.history) { charge in
                Button {
                    selectedCharge = charge.id
                } label: {
                    HStack(spacing: AFSpace.s8) {
                        Text(charge.postedDate, format: .dateTime.month(.abbreviated).day().year())
                            .font(AFFont.footnote)
                            .foregroundStyle(AFColor.inkDetail)
                        ProgressView(value: series.relativeSize(of: charge))
                            .tint(AFColor.inkSecondary)
                            .accessibilityHidden(true)
                        AmountText(amount: charge.amount, kind: .transaction, size: .regular,
                                   currencyCode: charge.currencyCode)
                            .fixedSize(horizontal: true, vertical: false)
                        Image(systemName: "chevron.forward")
                            .font(AFFont.caption).foregroundStyle(AFColor.inkSecondary)
                    }
                    .frame(minHeight: AFSpace.transactionRowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
