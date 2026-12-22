import SwiftUI

/// Both pager sizes render the same schedule. Expansion preferences live above the fold.
struct RecurringView: View {
    @Environment(RecurringViewModel.self) private var model
    @Environment(SyncController.self) private var sync
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var phase
    /// Nil until the scene reactivates or the day changes; until then "today" is read from the model's clock.
    @State private var refreshedToday: Date?
    private var today: Date { refreshedToday ?? model.today }

    private var calendarVisible: Bool { model.showCalendar ?? (sizeClass == .regular) }

    var body: some View {
        let month = model.month(today: today)
        List {
            VStack(alignment: .leading, spacing: AFSpace.s12) {
                if month.hasSchedules {
                    schedule(month)
                } else {
                    firstSchedule(month)
                }
            }
            .afContentInsets(top: AFSpace.s4, bottom: AFSpace.s16)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .buttonStyle(.plain)
        }
        .listStyle(.plain)
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(AFColor.bgCanvas)
        .refreshable { await sync.requestSync() }
        .onChange(of: phase) { if phase == .active { refreshedToday = model.today } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refreshedToday = model.today }
    }

    @ViewBuilder
    private func firstSchedule(_ month: RecurringMonth) -> some View {
        if month.suggestions.isEmpty {
            Text("Track a recurring payment").font(AFFont.headline)
            Text("Open a posted expense and tap the repeat icon to set a schedule. Suggestions appear after three similar payments to the same merchant.")
                .font(AFFont.body).foregroundStyle(AFColor.inkDetail)
        } else {
            Text("Suggested payments").font(AFFont.headline)
            Text("Choose which payments to include in your monthly forecast.")
                .font(AFFont.footnote).foregroundStyle(AFColor.inkDetail)
            ForEach(month.suggestions) { item in
                RecurringSuggestionRow(item: item) { model.suggestedEditor = item }
            }
        }
        RecurringCurrencyPicker(month: month)
    }

    @ViewBuilder
    private func schedule(_ month: RecurringMonth) -> some View {
        RecurringSummary(month: month, today: today)
        if calendarVisible {
            RecurringCalendar(month: month)
        }
        if !month.isPast {
            VStack(spacing: 0) {
                HStack {
                    header("Upcoming", count: month.upcoming.count)
                    Spacer()
                    if !calendarVisible { showCalendar }
                }
                .frame(minHeight: AFSpace.tagListRowHeight)
                ForEach(month.upcoming) { payment in
                    RecurringPaymentRow(payment: payment)
                }
                if month.upcoming.isEmpty {
                    Text(month.paid.isEmpty
                         ? "No payments scheduled for this month."
                         : "No more payments expected this month.")
                        .font(AFFont.footnote)
                        .foregroundStyle(AFColor.inkDetail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, AFSpace.s8)
                }
            }
        }
        if month.isPast && !calendarVisible { showCalendar }
        if !month.paid.isEmpty {
            VStack(spacing: 0) {
                Button {
                    model.showPaid.toggle()
                } label: {
                    HStack {
                        header("Paid", count: month.paid.count)
                        Spacer()
                        Image(systemName: AFSymbol.expand)
                            .font(AFFont.caption)
                            .rotationEffect(.degrees(model.showPaid ? 180 : 0))
                    }
                    .foregroundStyle(AFColor.inkDetail)
                    .frame(minHeight: AFSpace.tagListRowHeight)
                    .contentShape(Rectangle())
                }
                .accessibilityValue(model.showPaid ? "Expanded" : "Collapsed")
                if model.showPaid {
                    ForEach(month.paid) { payment in
                        RecurringPaymentRow(payment: payment)
                    }
                }
            }
        } else if month.isPast {
            Text("No recurring payments posted this month.")
                .font(AFFont.footnote).foregroundStyle(AFColor.inkDetail)
        }
        if !month.suggestions.isEmpty {
            Button {
                model.showSuggestions = true
            } label: {
                HStack(spacing: AFSpace.s8) {
                    Text("Suggested payments").font(AFFont.headline)
                    Spacer(minLength: 0)
                    HStack(spacing: AFSpace.s4) {
                        Text("View \(month.suggestions.count)")
                        Image(systemName: AFSymbol.linkArrow)
                    }
                    .font(AFFont.link)
                    .foregroundStyle(AFColor.inkSecondary)
                }
                .frame(minHeight: AFSpace.rowMinHeight)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("recurring-suggestions")
        }
    }

    private func header(_ title: String, count: Int) -> some View {
        HStack(spacing: AFSpace.s8) {
            Text(title).font(AFFont.headline).foregroundStyle(AFColor.inkPrimary)
            Text(count, format: .number).font(AFFont.subhead).foregroundStyle(AFColor.inkDetail)
        }
    }

    private var showCalendar: some View {
        Button { model.showCalendar = true } label: {
            HStack(spacing: AFSpace.s4) {
                Image(systemName: AFSymbol.calendar)
                Text("Calendar")
            }
        }
            .font(AFFont.link)
            .foregroundStyle(AFColor.inkDetail)
            .accessibilityIdentifier("show-recurring-calendar")
    }
}

struct RecurringFilterMenu: View {
    @Environment(RecurringViewModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Menu {
            Picker("Account", selection: $model.selectedAccount) {
                Text("All accounts").tag(nil as AccountID?)
                ForEach(model.accounts) { account in
                    Text(account.name).tag(Optional(account.id))
                }
            }
        } label: {
            Label("Filter recurring payments", systemImage: model.currentAccount == nil ? AFSymbol.filter : "line.3.horizontal.decrease.circle.fill")
        }
        .accessibilityIdentifier("recurring-filter")
    }
}
