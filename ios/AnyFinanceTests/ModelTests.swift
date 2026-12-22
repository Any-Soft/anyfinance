import Foundation
import Testing
@testable import AnyFinance

private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

private func makeTransaction(
    _ id: String,
    amount: Decimal,
    at date: Date,
    kind: TransactionKind = .regular
) -> Transaction {
    Transaction(
        simplefinId: id,
        accountID: "ACT-test",
        amount: amount,
        currencyCode: "USD",
        postedDate: date,
        isPending: false,
        merchant: id,
        originalDescription: id,
        categoryID: nil,
        kind: kind,
        notes: nil
    )
}

@Suite("Transaction grouping")
struct TransactionGroupingTests {
    // 2026-11-10 12:00 UTC and friends.
    private let day1Noon = Date(timeIntervalSince1970: 1_794_312_000)
    private let day1Evening = Date(timeIntervalSince1970: 1_794_312_000 + 6 * 3600)
    private let day2Noon = Date(timeIntervalSince1970: 1_794_312_000 + 24 * 3600)

    @Test func groupsByDayNewestFirst() {
        let groups = TransactionDay.group(
            [
                makeTransaction("a", amount: -10, at: day1Noon),
                makeTransaction("b", amount: -5, at: day2Noon),
                makeTransaction("c", amount: 20, at: day1Evening),
            ],
            calendar: utc
        )
        #expect(groups.count == 2)
        #expect(groups[0].transactions.map(\.simplefinId) == ["b"])
        // Within a day: newest first.
        #expect(groups[1].transactions.map(\.simplefinId) == ["c", "a"])
        #expect(groups[0].day > groups[1].day)
    }

    @Test func dayTotalIgnoresTransfers() {
        let groups = TransactionDay.group(
            [
                makeTransaction("spend", amount: -10, at: day1Noon),
                makeTransaction("pay", amount: 100, at: day1Noon),
                makeTransaction("move", amount: -500, at: day1Noon, kind: .transfer),
            ],
            calendar: utc
        )
        #expect(groups.count == 1)
        #expect(groups[0].total == 90)
    }

    @Test func emptyInputGivesNoGroups() {
        #expect(TransactionDay.group([], calendar: utc).isEmpty)
    }
}

@Suite("Accounts")
struct AccountModelTests {
    private func account(_ id: String, _ type: AccountType, balance: Decimal, limit: Decimal? = nil) -> Account {
        Account(
            simplefinId: id,
            name: id,
            institution: nil,
            type: type,
            currencyCode: "USD",
            balance: balance,
            availableBalance: nil,
            creditLimit: limit,
            balanceDate: Date(timeIntervalSince1970: 0)
        )
    }

    @Test func groupsFollowDisplayOrderAndSkipEmpty() {
        let groups = AccountGroup.group([
            account("loan", .loan, balance: -100),
            account("chk", .depository, balance: 50),
            account("card", .creditCard, balance: -20),
        ])
        #expect(groups.map(\.type) == [.creditCard, .depository, .loan])
        #expect(groups[1].total == 50)
    }

    @Test func utilizationOnlyForCardsWithLimit() {
        #expect(account("c", .creditCard, balance: -250, limit: 1000).utilization == 0.25)
        #expect(account("c", .creditCard, balance: -250).utilization == nil)
        #expect(account("d", .depository, balance: 250, limit: 1000).utilization == nil)
    }

    @Test func monogramFallsBackToName() {
        #expect(account("x", .other, balance: 0).monogram == "X")
    }
}

@Suite("Balance series")
struct BalanceSeriesTests {
    private func series(days: Int, endValue: Decimal) -> [BalancePoint] {
        let end = Date(timeIntervalSince1970: 1_794_312_000)
        return (0..<days).map { index in
            let offset = days - 1 - index
            let date = utc.date(byAdding: .day, value: -offset, to: end) ?? end
            return BalancePoint(date: date, value: endValue - Decimal(offset))
        }
    }

    @Test func changeIsFirstToLast() {
        let change = BalanceChange(points: [
            BalancePoint(date: Date(timeIntervalSince1970: 0), value: 100),
            BalancePoint(date: Date(timeIntervalSince1970: 1), value: 110),
        ])
        #expect(change.amount == 10)
        #expect(change.isIncrease)
        #expect(abs((change.fraction ?? 0) - 0.1) < 0.0001)
    }

    @Test func changeHandlesEmptyAndZeroBase() {
        #expect(BalanceChange(points: []).amount == 0)
        let zeroBase = BalanceChange(points: [
            BalancePoint(date: Date(timeIntervalSince1970: 0), value: 0),
            BalancePoint(date: Date(timeIntervalSince1970: 1), value: 5),
        ])
        #expect(zeroBase.fraction == nil)
    }

    @Test func timeframesFilterBackFromNewestPoint() {
        let points = series(days: 400, endValue: 1000)
        #expect(Timeframe.all.filter(points, calendar: utc).count == 400)
        #expect(Timeframe.week.filter(points, calendar: utc).count == 8)
        let year = Timeframe.year.filter(points, calendar: utc)
        #expect(year.count >= 365 && year.count <= 367)
        #expect(Timeframe.week.filter([], calendar: utc).isEmpty)
    }
}

@Suite("AmountFormat")
struct AmountFormatTests {
    private let us = Locale(identifier: "en_US")

    @Test func transactionInflowGetsPlusOutflowIsPlain() {
        #expect(AmountFormat.string(Decimal(1200), kind: .transaction, locale: us) == "+$1,200.00")
        #expect(AmountFormat.string(Decimal(675) / 100, kind: .transaction, locale: us) == "+$6.75")
        #expect(AmountFormat.string(Decimal(-675) / 100, kind: .transaction, locale: us) == "$6.75")
    }

    @Test func balanceNegativeGetsTrueMinus() {
        #expect(AmountFormat.string(Decimal(-123_450) / 100, kind: .balance, locale: us) == "\u{2212}$1,234.50")
        #expect(AmountFormat.string(Decimal(5), kind: .balance, fractionDigits: 0, locale: us) == "$5")
    }

    @Test func transfersUsePlainAmountsAndAnnounceTheirDirection() {
        #expect(AmountFormat.string(500, kind: .transfer, locale: us) == "$500.00")
        #expect(AmountFormat.string(-500, kind: .transfer, locale: us) == "$500.00")
        #expect(AmountFormat.spoken(500, kind: .transfer, locale: us) == "Transferred in $500.00")
        #expect(AmountFormat.spoken(-500, kind: .transfer, locale: us) == "Transferred out $500.00")
        #expect(AmountFormat.spoken(0, kind: .transfer, locale: us) == "Transfer $0.00")
    }

    @Test func spokenTextNamesDirection() {
        #expect(AmountFormat.spoken(-10, kind: .transaction, locale: us) == "Spent $10.00")
        #expect(AmountFormat.spoken(10, kind: .transaction, locale: us) == "Received $10.00")
        #expect(AmountFormat.spoken(-10, kind: .balance, locale: us) == "Negative $10.00")
    }
}

@Suite("Transaction filter")
struct TransactionFilterTests {
    @Test func filtersMatchExpectedRows() {
        let date = Date(timeIntervalSince1970: 1_794_312_000)
        var pending = makeTransaction("p", amount: -1, at: date)
        pending.isPending = true
        let plain = makeTransaction("r", amount: -1, at: date)

        #expect(TransactionFilter.all.matches(plain))
        #expect(TransactionFilter.pending.matches(pending))
        #expect(!TransactionFilter.pending.matches(plain))
    }
}
