import Foundation
import SwiftData
import Testing
@testable import AnyFinance

@Suite("Transaction date edits")
struct TransactionDateTests {
    private static let calendar = Calendar.current

    private static func day(_ offset: Int, from date: Date = CatHarness.t0) throws -> Date {
        try #require(calendar.date(byAdding: .day, value: offset, to: date))
    }

    @MainActor
    private func synced(_ h: CatHarness) async -> (store: FinanceStore, viewModel: TransactionsViewModel) {
        let store = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: h.store), source: .synced)
        await store.load()
        return (store, TransactionsViewModel(store: store, appState: AppState()))
    }

    @Test @MainActor func chosenDaySurvivesResyncAndResetRestoresTheLatestBankDate() async throws {
        let h = try await CatHarness()
        try await h.sync([("one", "Shop", -5), ("two", "Shop", -6)])
        let (store, vm) = await synced(h)
        let id = CatHarness.id("one")
        let moved = try Self.day(-40)
        var draft = try #require(vm.dateDraft(for: id))
        #expect(draft.originalDate == nil)
        #expect(!draft.hasChanges)
        draft.selection = moved
        #expect(draft.hasChanges)
        #expect(store.transaction(id)?.postedDate == CatHarness.t0)
        try await vm.saveDate(draft)
        let saved = try #require(store.transaction(id))
        #expect(Self.calendar.isDate(saved.postedDate, inSameDayAs: moved))
        #expect(saved.bankDate == CatHarness.t0)
        #expect(vm.detail(for: id)?.dateText == TransactionsViewModel.formattedDate(
            moved, now: Date(), calendar: .current, locale: .current))

        // The bank moves its own date back a day. The chosen day stays.
        try await h.sync([("two", "Shop", -6), ("one", "Shop", -5)])
        let reopened = FinanceDataStore(modelContainer: h.container)
        let row = try #require(try await reopened.transactions(accountID: nil).first { $0.id == id })
        #expect(Self.calendar.isDate(row.postedDate, inSameDayAs: moved))
        #expect(row.bankDate == CatHarness.t0 - CatHarness.day)
        #expect(try await h.transaction("two").bankDate == nil)

        await store.load(force: true)
        var reset = try #require(vm.dateDraft(for: id))
        #expect(reset.originalDateText != nil)
        #expect(reset.canReset)
        reset.resetToOriginal()
        #expect(reset.hasChanges)
        #expect(!reset.canReset)
        // Resetting changes only the draft until it is saved.
        #expect(try await h.transaction("one").bankDate != nil)
        try await vm.saveDate(reset)
        for restored in [store.transaction(id), try await h.transaction("one")] {
            #expect(restored?.postedDate == CatHarness.t0 - CatHarness.day)
            #expect(restored?.bankDate == nil)
        }
        #expect(vm.dateDraft(for: id)?.originalDateText == nil)

        // With no override left, later bank corrections apply again.
        try await h.sync([("one", "Shop", -5), ("two", "Shop", -6)])
        #expect(try await h.transaction("one").postedDate == CatHarness.t0)
    }

    @Test @MainActor func pickingTheBanksOwnDayClearsTheOverride() async throws {
        let h = try await CatHarness()
        try await h.sync([("one", "Shop", -5)])
        let (store, vm) = await synced(h)
        let id = CatHarness.id("one")
        var draft = try #require(vm.dateDraft(for: id))
        draft.selection = try Self.day(-3)
        try await vm.saveDate(draft)
        var back = try #require(vm.dateDraft(for: id))
        back.selection = Self.calendar.startOfDay(for: CatHarness.t0)
        try await vm.saveDate(back)
        #expect(store.transaction(id)?.postedDate == CatHarness.t0)
        #expect(try await h.transaction("one").bankDate == nil)
    }

    @Test @MainActor func failedSaveDoesNotPublishTheChosenDay() async throws {
        let h = try await CatHarness()
        try await h.sync([("one", "Shop", -5)])
        let (store, vm) = await synced(h)
        let id = CatHarness.id("one")
        var draft = try #require(vm.dateDraft(for: id))
        draft.selection = try Self.day(-3)
        // Model the transaction disappearing while its editor remains on screen.
        try await h.store.removeSimpleFINData()
        await #expect(throws: TransactionEditError.self) { try await vm.saveDate(draft) }
        #expect(store.transaction(id)?.postedDate == CatHarness.t0)
        #expect(store.transaction(id)?.bankDate == nil)
    }

    @Test func pendingPruningStillUsesTheBankDate() async throws {
        let h = try await CatHarness()
        func set(_ transactions: [SFTransaction]) -> SFAccountSet {
            SFAccountSet(protocolVersion: 1, messages: [], accounts: [SFAccount(
                id: CatHarness.accountID, connectionID: nil, institution: nil, name: "Everyday Checking", currency: "USD",
                balance: 100, availableBalance: nil, balanceDate: CatHarness.t0, transactions: transactions
            )])
        }
        let start = CatHarness.t0 - 10 * CatHarness.day
        let pending = SFTransaction(id: "one", posted: nil, amount: -5, description: "Shop",
                                    transactedAt: CatHarness.t0, pending: true)
        _ = try await h.store.apply(set([pending]), syncedAt: CatHarness.t0, fetchStart: start)
        // The chosen day is outside the fetch window, but the bank's date is inside it.
        try await h.store.setDateOverride(CalendarDay(try Self.day(-40)), forTransactionKey: CatHarness.id("one").rawValue)
        let summary = try await h.store.apply(set([]), syncedAt: CatHarness.t0, fetchStart: start)
        #expect(summary.prunedPending == 1)
        #expect(try await h.store.transactions(accountID: nil).isEmpty)
    }

    @Test @MainActor func chosenDayDrivesGroupingTotalsAndRecurring() async throws {
        typealias F = VMFixture
        let store = F.store(transactions: [
            F.tx("oct", F.date(2026, 10, 22), dollars: -137, merchant: "Water Utility"),
            F.tx("sep", F.date(2026, 9, 22), dollars: -129, merchant: "Water Utility"),
            F.tx("aug", F.date(2026, 8, 22), dollars: -112, merchant: "Water Utility"),
            F.tx("shop", F.date(2026, 10, 31), dollars: -40),
        ])
        let vm = TransactionsViewModel(store: store, appState: AppState(), now: { F.now }, calendar: F.calendar, locale: F.locale)
        let recurring = RecurringViewModel(store: store, calendar: F.calendar, now: { F.now })
        let suggestion = try #require(recurring.month().suggestions.first)
        recurring.save(suggestion, schedule: suggestion.schedule)
        recurring.selectedMonth = F.date(2026, 10, 1)
        let before = MonthlySpending(transactions: store.transactions, now: F.now, calendar: F.calendar)
        #expect(before.spent == 0)
        #expect(before.lastMonthTotal == 177)

        for (name, date) in [("shop", F.date(2026, 11, 2)), ("oct", F.date(2026, 10, 20))] {
            let id = try #require(store.transactions.first { $0.simplefinId == name }?.id)
            var draft = try #require(vm.dateDraft(for: id))
            draft.selection = date
            try await vm.saveDate(draft)
        }

        let after = MonthlySpending(transactions: store.transactions, now: F.now, calendar: F.calendar)
        #expect(after.spent == 40)
        #expect(after.lastMonthTotal == 137)
        let days = TransactionDay.group(store.transactions, calendar: F.calendar).map(\.day)
        #expect(days.prefix(2) == [F.date(2026, 11, 2, 0), F.date(2026, 10, 20, 0)])
        let paid = try #require(recurring.month().paid.first)
        #expect(F.calendar.isDate(paid.date, inSameDayAs: F.date(2026, 10, 20)))
    }

    @Test func calendarDayIsTheSameDayInEveryTimeZone() throws {
        let day = try #require(CalendarDay(storage: "2026-03-08"))
        #expect(day.storage == "2026-03-08")
        for name in ["Pacific/Kiritimati", "America/Los_Angeles", "America/Sao_Paulo", "Pacific/Pago_Pago"] {
            let zone = try #require(TimeZone(identifier: name))
            #expect(CalendarDay(day.date(in: zone), timeZone: zone) == day)
        }
        for text in ["", "2026-02-30", "2026-13-01", "2026-03", "2026-03-08-01", "March 8"] {
            #expect(CalendarDay(storage: text) == nil)
        }
    }
}
