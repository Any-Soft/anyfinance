import SwiftUI

struct RecurringSummary: View {
    @Environment(RecurringViewModel.self) private var model
    let month: RecurringMonth
    let today: Date

    var body: some View {
        VStack(spacing: AFSpace.s4) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    headline.fixedSize()
                    Spacer()
                    monthPicker.fixedSize()
                }
                VStack(alignment: .leading, spacing: AFSpace.s4) {
                    monthPicker
                    headline
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !month.isPast && month.total > 0 {
                ProgressView(value: month.progress)
                    .tint(AFColor.chart)
                    .accessibilityLabel("Portion paid")
                HStack {
                    Text(month.money(month.spent) + " paid")
                    Spacer()
                    Text(month.money(month.total) + " expected")
                }
                .font(AFFont.link)
                .foregroundStyle(AFColor.inkDetail)
            }
            RecurringCurrencyPicker(month: month)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recurring-summary")
    }

    private var headline: some View {
        HStack(alignment: .firstTextBaseline, spacing: AFSpace.s8) {
            Text(month.money(month.isPast ? month.spent : month.remaining))
                .font(AFFont.heroAmount.weight(.medium))
                .lineLimit(1).minimumScaleFactor(0.65)
                .layoutPriority(1)
            Text(month.isPast ? "paid" : "left to pay")
                .font(AFFont.link).foregroundStyle(AFColor.inkDetail)
        }
        .accessibilityElement(children: .combine)
    }

    private var monthPicker: some View {
        Menu {
            Button("This month") { model.selectedMonth = nil }
            Picker("Month", selection: Binding(get: { month.start }, set: { model.selectedMonth = $0 })) {
                ForEach(model.monthOptions(today: today), id: \.self) { date in
                    Text(model.monthLabel(date, today: today)).tag(date)
                }
            }
        } label: {
            HStack(spacing: AFSpace.s4) {
                Text(model.monthLabel(month.start, today: today)).font(AFFont.link)
                Image(systemName: AFSymbol.expand).font(AFFont.caption).foregroundStyle(AFColor.inkSecondary)
            }
            .frame(minHeight: AFSpace.rowMinHeight)
        }
        .menuIndicator(.hidden)
        .accessibilityIdentifier("recurring-month")
    }
}

struct RecurringCurrencyPicker: View {
    @Environment(RecurringViewModel.self) private var model
    let month: RecurringMonth

    var body: some View {
        if month.currencies.count > 1 {
            Menu {
                ForEach(month.currencies, id: \.self) { currency in
                    Button(currency) { model.selectedCurrency = currency }
                }
            } label: {
                Label(month.currency, systemImage: "globe")
            }
            .font(AFFont.link)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
