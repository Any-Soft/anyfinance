import SwiftUI

struct PaymentScheduleEditor: View {
    @Environment(RecurringViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var schedule: PaymentSchedule
    let series: RecurringSeries
    let onSave: () -> Void

    init(series: RecurringSeries, onSave: @escaping () -> Void = {}) {
        self.series = series
        self.onSave = onSave
        _schedule = State(initialValue: series.schedule)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(series.name, value: series.money(series.estimate))
                    Text(series.accountName).font(AFFont.footnote).foregroundStyle(AFColor.inkDetail)
                    Picker("Repeats", selection: $schedule.frequency) {
                        ForEach(PaymentSchedule.Frequency.allCases, id: \.self) { frequency in
                            Text(frequency.rawValue).tag(frequency)
                        }
                    }
                    DatePicker("Payment date", selection: $schedule.anchor, displayedComponents: .date)
                } footer: {
                    Text("Choose a typical payment date. AnyFinance matches this merchant on this account near each repeat date. This only affects tracking.")
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                if series.isTracked {
                    StopTrackingButton(series: series) {
                        dismiss()
                        onSave()
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AFColor.bgCanvas)
            .navigationTitle(series.isTracked ? "Edit schedule" : "Mark as recurring")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: AFSymbol.close) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: AFSymbol.confirm) {
                        model.save(series, schedule: schedule)
                        dismiss()
                        onSave()
                    }
                    .accessibilityIdentifier("save-recurring-schedule")
                }
            }
        }
        .afSheetHorizontalBars()
        .presentationDetents([.medium, .large])
        .presentationBackground(AFColor.bgCanvas)
    }
}

struct StopTrackingButton: View {
    @Environment(RecurringViewModel.self) private var model
    @State private var confirmingStop = false
    let series: RecurringSeries
    let onStop: () -> Void

    var body: some View {
        Button("Stop tracking", systemImage: AFSymbol.stopTracking) { confirmingStop = true }
            .confirmationDialog("Stop tracking \(series.name)?", isPresented: $confirmingStop, titleVisibility: .visible) {
                Button("Stop tracking", role: .destructive) {
                    model.save(series, schedule: nil)
                    onStop()
                }
            } message: {
                Text("Only the schedule in AnyFinance is removed. Your payments and transaction history stay unchanged.")
            }
    }
}
