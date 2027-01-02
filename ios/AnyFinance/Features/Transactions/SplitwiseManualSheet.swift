import SwiftUI
import UIKit

/// The real pasteboard and opener behind `SplitwiseHandoff`.
@MainActor
struct UIKitSplitwiseHandoff: SplitwiseHandoff {
    func copy(_ text: String) { UIPasteboard.general.string = text }
    func canOpen(_ url: URL) -> Bool { UIApplication.shared.canOpenURL(url) }
    func open(_ url: URL) { UIApplication.shared.open(url) }
}

/// "Add to Splitwise" without the API: edit the details, copy them, open Splitwise, paste. Monochrome, no tag colors.
/// Everything it shows comes from `SplitwiseManualSheetModel`.
struct SplitwiseManualSheet: View {
    @Bindable var model: SplitwiseManualSheetModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let reason = model.reasonText {
                    Section {
                        Label(reason, systemImage: AFSymbol.attention)
                            .font(AFFont.callout)
                            .fixedSize(horizontal: false, vertical: true)
                            .afListRow()
                    }
                }
                detailsSection
                previewSection
                actionsSection
            }
            .font(AFFont.body)
            .afGroupedList()
            .navigationTitle("Add to Splitwise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Cancel", systemImage: AFSymbol.close) }
                }
            }
        }
        .afSheetHorizontalBars()
    }

    private var detailsSection: some View {
        Section {
            TextField("Description", text: $model.descriptionText)
                .afListRow()
            LabeledContent(model.currencyCode) {
                TextField("0.00", text: $model.costText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
            }
            .afListRow()
            DatePicker("Date", selection: $model.date, displayedComponents: .date)
                .environment(\.calendar, model.calendar)
                .environment(\.timeZone, model.calendar.timeZone)
                .afListRow()
            TextField("Note (optional)", text: $model.note, axis: .vertical)
                .lineLimit(1...3)
                .afListRow()
        } header: {
            SectionHeader("Expense")
        } footer: {
            if let message = model.validationMessage {
                Label(message, systemImage: AFSymbol.attention).font(AFFont.footnote)
            }
        }
    }

    private var previewSection: some View {
        Section {
            Text(model.shareText ?? "—")
                .font(AFFont.callout.monospaced())
                .foregroundStyle(model.shareText == nil ? AFColor.inkTertiary : AFColor.inkPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .afListRow()
        } header: {
            SectionHeader("What gets copied")
        }
    }

    private var actionsSection: some View {
        Section {
            Button {
                model.copyAndOpen()
            } label: {
                Label("Copy & open Splitwise", systemImage: AFSymbol.openExternal)
            }
            .disabled(!model.canCopy)
            .afListRow()

            ShareLink(item: model.shareText ?? "") {
                Label("Share…", systemImage: AFSymbol.share)
            }
            .disabled(!model.canCopy)
            .afListRow()

            Button {
                model.markAdded()
                dismiss()
            } label: {
                Label("Mark as added to Splitwise", systemImage: AFSymbol.confirm)
            }
            .afListRow()
        } footer: {
            Text(model.didCopy
                 ? "Copied. Paste it into a new expense in Splitwise, then come back and mark it as added."
                 : "Copies the details, then opens the Splitwise app. Nothing is sent to Splitwise from here.")
        }
    }
}

#Preview("Add to Splitwise (by hand)") {
    let transaction = PreviewData.snapshot.transactions[0]
    SplitwiseManualSheet(model: SplitwiseManualSheetModel(
        transactionID: transaction.id, merchant: transaction.merchant, amount: transaction.amount,
        currencyCode: transaction.currencyCode, date: transaction.postedDate, reason: .planRestricted,
        handoff: UIKitSplitwiseHandoff(), onMarked: { _ in }
    ))
}
