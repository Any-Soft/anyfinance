import SwiftUI

struct RecurringSuggestions: View {
    @Environment(RecurringViewModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editor: RecurringSeries?

    var body: some View {
        let suggestions = model.month().suggestions
        NavigationStack {
            List {
                ForEach(suggestions) { item in
                    RecurringSuggestionRow(item: item) { editor = item }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
            .overlay {
                if suggestions.isEmpty {
                    ContentUnavailableView("No more suggestions", systemImage: AFSymbol.recurring)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(AFColor.bgCanvas)
            .navigationTitle("Suggested payments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: AFSymbol.close) { dismiss() }
                }
            }
            .sheet(item: $editor) { PaymentScheduleEditor(series: $0) }
        }
        .afSheetHorizontalBars()
        .presentationDetents([.medium, .large])
        .presentationBackground(AFColor.bgCanvas)
    }
}

struct RecurringSuggestionRow: View {
    @Environment(RecurringViewModel.self) private var model
    let item: RecurringSeries
    let track: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: AFSpace.s4) {
            HStack(alignment: .firstTextBaseline, spacing: AFSpace.s8) {
                Text(item.name).font(AFFont.subhead)
                Spacer(minLength: 0)
                AmountText(amount: item.estimate, kind: .balance, currencyCode: item.key.currency)
            }
            Text("\(item.accountName) · \(item.schedule.frequency.rawValue)")
                .font(AFFont.footnote)
                .foregroundStyle(AFColor.inkDetail)
            HStack(spacing: AFSpace.s16) {
                Button("Track", action: track).font(AFFont.subhead)
                Button("Dismiss") { model.save(item, schedule: nil) }
                    .font(AFFont.link).foregroundStyle(AFColor.inkDetail)
            }
            .frame(minHeight: AFSpace.tagListRowHeight)
            .buttonStyle(.borderless)
        }
    }
}
