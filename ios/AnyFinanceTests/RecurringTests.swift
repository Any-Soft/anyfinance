import Foundation
import Testing
@testable import AnyFinance

@MainActor
struct RecurringTests {
    typealias F = VMFixture
    private let calendar = F.calendar

    private var monthly: [Transaction] {
        [F.tx("oct", F.date(2026, 10, 22), dollars: -137, merchant: "Water Utility"),
         F.tx("sep", F.date(2026, 9, 22), dollars: -129, merchant: "water  utility "),
         F.tx("aug", F.date(2026, 8, 22), dollars: -112, merchant: "Water Utility")]
    }

    private func model(_ charges: [Transaction]) -> RecurringViewModel {
        RecurringViewModel(store: F.store(transactions: charges), calendar: calendar)
    }

    @Test func threePostedBillsSuggestButDoNotCountUntilTracked() throws {
        let store = F.store(transactions: monthly)
        let vm = RecurringViewModel(store: store, calendar: calendar)
        let before = vm.month(today: F.now)
        #expect(before.total == 0)
        #expect(!before.hasSchedules)
        #expect(before.suggestions.count == 1)
        let suggestion = try #require(before.suggestions.first)
        #expect(suggestion.schedule.frequency == .monthly)
        vm.save(suggestion, schedule: suggestion.schedule)
        let after = vm.month(today: F.now)
        #expect(after.suggestions.isEmpty)
        #expect(after.hasSchedules)
        #expect(after.remaining == 126)
        #expect(after.paid.isEmpty)
        #expect(after.upcoming.first?.isEstimated == true)
        #expect(after.upcoming.first?.date == F.date(2026, 11, 22, 0))
        #expect(after.days.filter(\.hasUpcoming).count == 1)
        #expect(after.days.first(where: \.isToday)?.date == F.date(2026, 11, 12, 0))
        #expect(store.transactions == monthly)
        vm.selectedMonth = F.date(2026, 10, 1)
        let prior = vm.month(today: F.now)
        #expect(prior.spent == 137)
        #expect(prior.progress == 1)
        #expect(prior.paid.first?.transaction?.id == monthly[0].id)
        #expect(prior.days.filter(\.hasPaid).count == 1)
        #expect(prior.upcoming.isEmpty)
        #expect(vm.monthOptions(today: F.now).count == 25)
        #expect(vm.monthLabel(F.now, today: F.now) != vm.monthLabel(F.date(2025, 11, 1), today: F.now))
    }

    @Test func upcomingRowsUseTheLastMatchingTagsAndPaidRowsKeepTheirOwn() throws {
        var sample = monthly
        sample[0].setManualTags([F.dining.id, F.groceries.id])
        sample[1].setManualTags([F.groceries.id])
        let store = F.store(transactions: sample)
        let vm = RecurringViewModel(store: store, calendar: calendar)
        let series = try #require(vm.month(today: F.now).suggestions.first)
        vm.save(series, schedule: series.schedule)
        let upcoming = try #require(vm.month(today: F.now).upcoming.first)
        #expect(upcoming.row.tags.map(\.name) == [F.dining.name, F.groceries.name])
        #expect(upcoming.row.amount == 126)
        #expect(upcoming.row.amountKind == .balance)
        #expect(upcoming.row.accountName == F.checking.name)
        #expect(upcoming.transaction == nil)
        #expect(upcoming.isEstimated)
        store.setTags([], for: sample[0].id)
        #expect(vm.month(today: F.now).upcoming.first?.row.tags.isEmpty == true)
        vm.selectedMonth = sample[1].postedDate
        let paid = try #require(vm.month(today: F.now).paid.first)
        #expect(paid.row.tags.map(\.name) == [F.groceries.name])
        #expect(paid.row.id == sample[1].id)
        #expect(paid.row.amount == sample[1].amount)
        #expect(!paid.isEstimated)
    }

    @Test func ignoresUnrelatedChargesAndNeverMixesAccountsOrCurrencies() {
        for i in 0..<8 {
            var sample = monthly
            switch i {
            case 0: sample[0].kind = .transfer
            case 1: sample[0].isPending = true
            case 2: sample[0].kind = .income
            case 3: sample[0].amount = 10
            case 4: sample[0].accountID = F.card.id
            case 5: sample[0].currencyCode = "CAD"
            case 6: sample[0].amount = -500
            default: sample[0].merchant = "Different"
            }
            #expect(model(sample).month(today: F.now).suggestions.isEmpty)
        }
        #expect(model(monthly).month(today: F.date(2027, 1, 2)).suggestions.isEmpty)
    }

    @Test func editsInvalidateCachedPatterns() throws {
        let store = F.store(transactions: monthly)
        let vm = RecurringViewModel(store: store, calendar: calendar)
        let item = try #require(vm.month(today: F.now).suggestions.first)
        vm.save(item, schedule: item.schedule)
        #expect(vm.month(today: F.now).remaining == 126)
        store.setAccountHidden(true, for: F.checking.id)
        #expect(vm.month(today: F.now).total == 0)
        store.setAccountHidden(false, for: F.checking.id)
        #expect(vm.month(today: F.now).remaining == 126)
        var tag = F.dining
        tag.includesInSpending = false
        store.updateTag(tag)
        store.setTags([tag.id], for: monthly[0].id)
        #expect(vm.month(today: F.now).remaining == Decimal(string: "120.50"))
        tag.includesInSpending = true
        store.updateTag(tag)
        #expect(vm.month(today: F.now).remaining == 126)
    }

    @Test func hidingOrExcludingRemovesPayments() throws {
        var hidden = F.checking
        hidden.isHidden = true
        let hiddenModel = RecurringViewModel(store: F.store(transactions: monthly, accounts: [hidden]))
        #expect(hiddenModel.month(today: F.now).suggestions.isEmpty)
        #expect(!hiddenModel.canTrack(monthly[0].id))
        var excluded = F.dining
        excluded.includesInSpending = false
        var charge = monthly[0]
        charge.setManualTags([excluded.id])
        let store = F.store(transactions: [charge])
        store.updateTag(excluded)
        let vm = RecurringViewModel(store: store)
        #expect(vm.editor(for: charge.id) == nil)
        #expect(!vm.canTrack(charge.id))
    }

    @Test func manualScheduleAndFilterRespectMultipleCurrencies() throws {
        var other = monthly[0]
        other.currencyCode = "CAD"
        other.accountID = F.card.id
        let vm = model([monthly[0], other])
        for charge in [monthly[0], other] {
            let item = try #require(vm.editor(for: charge.id))
            vm.save(item, schedule: item.schedule)
        }
        let summary = vm.month(today: F.now)
        #expect(summary.currencies == ["CAD", "USD"])
        #expect(summary.currency == "USD")
        #expect(summary.remaining == 137)
        vm.selectedAccount = F.card.id
        #expect(vm.month(today: F.now).currency == "CAD")
        #expect(vm.month(today: F.now).upcoming.count == 1)
    }

    @Test func markerFollowsConfirmedPaymentsAcrossFiltersAndScheduleChanges() throws {
        let oneOff = F.tx("extra", F.date(2026, 10, 21, 23), dollars: -490, merchant: "Water Utility")
        let store = F.store(transactions: monthly + [oneOff])
        let vm = RecurringViewModel(store: store, calendar: calendar)
        let saved = try #require(vm.editor(for: monthly[0].id))
        #expect(!vm.isRecurring(monthly[0].id, today: F.now))
        vm.save(saved, schedule: PaymentSchedule(frequency: .monthly, anchor: monthly[0].postedDate))
        vm.selectedMonth = F.date(2027, 1, 1)
        vm.selectedAccount = F.card.id
        vm.selectedCurrency = "CAD"
        for charge in monthly {
            #expect(vm.isRecurring(charge.id, today: F.now))
        }
        #expect(!vm.isRecurring(oneOff.id, today: F.now))
        vm.save(saved, schedule: PaymentSchedule(frequency: .monthly, anchor: oneOff.postedDate))
        #expect(!vm.isRecurring(monthly[0].id, today: F.now))
        #expect(vm.isRecurring(oneOff.id, today: F.now))
        store.setAccountHidden(true, for: F.checking.id)
        #expect(!vm.isRecurring(oneOff.id, today: F.now))
        store.setAccountHidden(false, for: F.checking.id)
        #expect(vm.isRecurring(oneOff.id, today: F.now))
        vm.save(saved, schedule: nil)
        #expect(!vm.isRecurring(oneOff.id, today: F.now))
    }

    @Test func oneChargePerPeriodFeedsBothPaidAndForecast() throws {
        let oneOff = F.tx("extra", F.date(2026, 10, 21, 23), dollars: -490, merchant: "Water Utility")
        let vm = model(monthly + [oneOff])
        let item = try #require(vm.editor(for: monthly[0].id))
        vm.save(item, schedule: PaymentSchedule(frequency: .monthly, anchor: monthly[0].postedDate))
        #expect(vm.month(today: F.now).remaining == 126)
        vm.selectedMonth = monthly[0].postedDate
        let october = vm.month(today: F.now)
        #expect(october.paid.count == 1)
        #expect(october.spent == 137)
    }

    @Test func matchingDayAcrossMonthBoundarySettlesJustOnce() throws {
        let actual = F.tx("early", F.date(2026, 10, 31), dollars: -37, merchant: "Internet")
        let vm = model([actual])
        let item = try #require(vm.editor(for: actual.id))
        vm.save(item, schedule: PaymentSchedule(frequency: .monthly, anchor: F.date(2026, 11, 1)))
        #expect(vm.month(today: F.now).upcoming.isEmpty)
        vm.selectedMonth = actual.postedDate
        #expect(vm.month(today: F.now).spent == 37)
        vm.selectedMonth = F.date(2026, 12, 1)
        #expect(vm.month(today: F.now).remaining == 37)
    }

    @Test func anchorsAndCadencesHandleShortMonths() throws {
        let anchor = F.date(2025, 12, 31)
        for frequency in PaymentSchedule.Frequency.allCases {
            let rule = PaymentSchedule(frequency: frequency, anchor: anchor)
            let charges = (0...2).reversed().map { i in
                F.tx("item\(i)", rule.occurrence(i, calendar: calendar), dollars: -100, merchant: "Coverage")
            }
            let found = try #require(PaymentSchedule.suggest(charges, today: charges[0].postedDate, calendar: calendar))
            #expect(found.frequency == frequency)
            if frequency == .monthly {
                let march = try #require(calendar.dateInterval(of: .month, for: F.date(2026, 3, 4)))
                #expect(found.dates(in: march, calendar: calendar) == [F.date(2026, 3, 31, 0)])
            }
        }
    }

    @Test func oneEarlyPostingKeepsPaymentsOnTheFirst() throws {
        // Newest first, then the due date expected in a later month.
        let cases: [(frequency: PaymentSchedule.Frequency, posted: [Date], next: Date)] = [
            (.monthly, [F.date(2026, 3, 1), F.date(2026, 1, 31), F.date(2026, 1, 1)], F.date(2026, 4, 1, 0)),
            (.monthly, [F.date(2026, 1, 31), F.date(2026, 1, 1), F.date(2025, 12, 1)], F.date(2026, 3, 1, 0)),
            (.monthly, [F.date(2026, 4, 1), F.date(2026, 3, 1), F.date(2026, 1, 31)], F.date(2026, 5, 1, 0)),
            (.monthly, [F.date(2026, 4, 1), F.date(2026, 2, 28), F.date(2026, 2, 1)], F.date(2026, 5, 1, 0)),
            (.monthly, [F.date(2026, 6, 1), F.date(2026, 4, 30), F.date(2026, 4, 1)], F.date(2026, 7, 1, 0)),
            (.quarterly, [F.date(2026, 7, 1), F.date(2026, 3, 31), F.date(2026, 1, 1)], F.date(2026, 10, 1, 0)),
            (.yearly, [F.date(2027, 1, 1), F.date(2025, 12, 31), F.date(2025, 1, 1)], F.date(2028, 1, 1, 0))
        ]
        for item in cases {
            let charges = item.posted.enumerated().map { F.tx("rent\($0)", $1, dollars: -100, merchant: "Rent") }
            let found = try #require(PaymentSchedule.suggest(charges, today: item.posted[0], calendar: calendar))
            #expect(found.frequency == item.frequency)
            for date in item.posted {
                let due = try #require(found.dueDate(matching: date, calendar: calendar))
                #expect(calendar.component(.day, from: due) == 1)
            }
            let month = try #require(calendar.dateInterval(of: .month, for: item.next))
            #expect(found.dates(in: month, calendar: calendar) == [item.next])
        }
    }

    @Test func monthEndPaymentsStayAtMonthEnd() throws {
        // The second sample's February payment posted a day late, on March 1.
        for february in [F.date(2026, 2, 28), F.date(2026, 3, 1)] {
            let charges = [F.date(2026, 3, 31), february, F.date(2026, 1, 31)].enumerated().map {
                F.tx("loan\($0)", $1, dollars: -100, merchant: "Loan")
            }
            let found = try #require(PaymentSchedule.suggest(charges, today: F.date(2026, 3, 31), calendar: calendar))
            #expect(found.frequency == .monthly)
            #expect(found.dueDate(matching: february, calendar: calendar) == F.date(2026, 2, 28, 0))
            for next in [F.date(2026, 4, 30, 0), F.date(2026, 5, 31, 0)] {
                let month = try #require(calendar.dateInterval(of: .month, for: next))
                #expect(found.dates(in: month, calendar: calendar) == [next])
            }
        }
    }

    @Test func newestEarlyOrLatePostingKeepsTheEarlierWeekday() throws {
        // Two payments exactly one interval apart, then one that posted off schedule by each tolerated amount.
        for (frequency, step, offsets) in [(PaymentSchedule.Frequency.weekly, 7, [-1, 1]),
                                           (.biweekly, 14, [-2, -1, 1, 2])] {
            let first = F.date(2026, 6, 5)
            func day(_ offset: Int) throws -> Date {
                try #require(calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: first)))
            }
            for offset in offsets {
                let posted = [try day(2 * step + offset), try day(step), first]
                let charges = posted.enumerated().map { F.tx("pass\($0)", $1, dollars: -100, merchant: "Pass") }
                let found = try #require(PaymentSchedule.suggest(charges, today: posted[0], calendar: calendar))
                #expect(found.frequency == frequency)
                for (index, date) in posted.enumerated() {
                    #expect(found.dueDate(matching: date, calendar: calendar) == (try day((2 - index) * step)))
                }
                let ahead = DateInterval(start: try day(2 * step + 1), end: try day(5 * step))
                #expect(found.dates(in: ahead, calendar: calendar) == [try day(3 * step), try day(4 * step)])
                // Stale one day after the next payment's tolerance ends.
                let limit = 3 * step + frequency.tolerance
                #expect(PaymentSchedule.suggest(charges, today: try day(limit), calendar: calendar) != nil)
                #expect(PaymentSchedule.suggest(charges, today: try day(limit + 1), calendar: calendar) == nil)
            }
            let outside = [try day(2 * step + frequency.tolerance + 1), try day(step), first].enumerated().map {
                F.tx("outside\($0)", $1, dollars: -100, merchant: "Pass")
            }
            #expect(PaymentSchedule.suggest(outside, today: outside[0].postedDate, calendar: calendar) == nil)
        }
    }

    @Test func newestPostingStaysTheAnchorUnlessTheEarlierTwoAgree() throws {
        // Newest first. The newest agrees with one earlier payment or with neither.
        let cases: [(frequency: PaymentSchedule.Frequency, posted: [Date])] = [
            (.weekly, [F.date(2026, 6, 19), F.date(2026, 6, 12), F.date(2026, 6, 5)]),
            (.weekly, [F.date(2026, 6, 19), F.date(2026, 6, 13), F.date(2026, 6, 5)]),
            (.weekly, [F.date(2026, 6, 19), F.date(2026, 6, 12), F.date(2026, 6, 6)]),
            (.biweekly, [F.date(2026, 7, 3), F.date(2026, 6, 21), F.date(2026, 6, 5)]),
            (.biweekly, [F.date(2026, 7, 3), F.date(2026, 6, 19), F.date(2026, 6, 3)]),
            (.biweekly, [F.date(2026, 7, 3), F.date(2026, 6, 20), F.date(2026, 6, 4)])
        ]
        for item in cases {
            let charges = item.posted.enumerated().map { F.tx("pass\($0)", $1, dollars: -100, merchant: "Pass") }
            let found = try #require(PaymentSchedule.suggest(charges, today: item.posted[0], calendar: calendar))
            #expect(found == PaymentSchedule(frequency: item.frequency, anchor: item.posted[0]))
        }
    }

    @Test func weeklyShowsEveryOccurrenceAndNoDuplicateForecast() throws {
        let charge = F.tx("nov", F.date(2026, 11, 1), dollars: -25, merchant: "Gym")
        let vm = model([charge])
        let series = try #require(vm.editor(for: charge.id))
        vm.save(series, schedule: PaymentSchedule(frequency: .weekly, anchor: charge.postedDate))
        let month = vm.month(today: F.date(2026, 11, 3))
        #expect(month.paid.count == 1)
        #expect(month.upcoming.count == 4)
        #expect(month.total == 125)
        #expect(month.progress == 0.2)
        #expect(month.upcoming.first?.isEstimated == false)
        #expect(series.relativeSize(of: charge) == 1)
    }

    @Test func preferencesPersistWithoutMerchantNamesAndDemoIsIsolated() throws {
        let suite = "Recurring-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let snapshot = MockData.Snapshot(categories: [], groups: [], accounts: [F.checking],
                                         transactions: monthly, netWorthHistory: [])
        let store = FinanceStore(snapshot: snapshot, source: .synced)
        func reload() -> RecurringViewModel {
            RecurringViewModel(store: store, defaults: defaults, calendar: calendar)
        }
        let vm = reload()
        let item = try #require(vm.month(today: F.now).suggestions.first)
        vm.save(item, schedule: item.schedule)
        #expect(reload().month(today: F.now).remaining == 126)
        let data = try #require(defaults.data(forKey: "recurringSchedules.v1"))
        #expect(!String(decoding: data, as: UTF8.self).contains(item.name))
        let demo = RecurringViewModel(store: F.store(transactions: monthly), defaults: defaults, calendar: calendar)
        #expect(demo.month(today: F.now).total == 0)
        vm.save(item, schedule: nil)
        let stopped = reload().month(today: F.now)
        #expect(stopped.total == 0)
        #expect(stopped.suggestions.isEmpty)
        #expect(reload().editor(for: monthly[0].id) != nil)
    }
}
