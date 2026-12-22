import Foundation
import Testing
@testable import AnyFinance

@Suite("Splitwise money parsing")
struct SplitwiseMoneyTests {
    @Test func centsFromAnAmountIsAbsoluteAndRoundsHalfAwayFromZero() {
        #expect(SplitwiseMoney.cents(fromAmount: Decimal(string: "-68.30") ?? 0) == 6830)
        #expect(SplitwiseMoney.cents(fromAmount: Decimal(string: "12") ?? 0) == 1200)
        #expect(SplitwiseMoney.cents(fromAmount: Decimal(string: "10.005") ?? 0) == 1001)
        #expect(SplitwiseMoney.cents(fromAmount: Decimal(string: "-0.004") ?? 0) == 0)
    }

    @Test func stringsAreTwoDecimalPlaces() {
        #expect(SplitwiseMoney.string(cents: 1000) == "10.00")
        #expect(SplitwiseMoney.string(cents: 5) == "0.05")
        #expect(SplitwiseMoney.string(cents: 6830) == "68.30")
        #expect(SplitwiseMoney.string(cents: 0) == "0.00")
        #expect(SplitwiseMoney.string(cents: 123_456) == "1234.56")
    }

    @Test func typedAmountsParseToHundredths() {
        #expect(SplitwiseMoney.parseHundredths("12") == 1200)
        #expect(SplitwiseMoney.parseHundredths("12.5") == 1250)
        #expect(SplitwiseMoney.parseHundredths("12.50") == 1250)
        #expect(SplitwiseMoney.parseHundredths(".5") == 50)
        #expect(SplitwiseMoney.parseHundredths("12,50") == 1250)
        #expect(SplitwiseMoney.parseHundredths(" 33.33 ") == 3333)
        #expect(SplitwiseMoney.parseHundredths("0") == 0)
    }

    @Test func junkIsRejected() {
        for text in ["", " ", ".", "abc", "-1", "1.234", "1.2.3", "1e3", "$5", "12 50", "1,000.00"] {
            #expect(SplitwiseMoney.parseHundredths(text) == nil, "\(text)")
        }
    }
}

@Suite("Splitwise splits: equal")
struct SplitwiseEqualSplitTests {
    @Test func tenDollarsThreeWaysGivesTheExtraCentToThePayerFirst() {
        let owed = SplitwiseSplitCalculator.equalOwed(totalCents: 1000, participantIDs: [1, 2, 3], payerID: 1)
        #expect(owed == [1: 334, 2: 333, 3: 333])
        #expect(owed.values.reduce(0, +) == 1000)
    }

    @Test func leftoverOrderIsPayerThenAscendingUserID() {
        #expect(SplitwiseSplitCalculator.leftoverOrder(participantIDs: [9, 3, 5], payerID: 5) == [5, 3, 9])
        // Two leftover cents: payer, then the lowest id. 1001 / 3 = 333 r 2.
        let owed = SplitwiseSplitCalculator.equalOwed(totalCents: 1001, participantIDs: [9, 3, 5], payerID: 5)
        #expect(owed == [5: 334, 3: 334, 9: 333])
    }

    @Test func whenSomeoneElsePaidTheyGetTheCent() {
        let owed = SplitwiseSplitCalculator.equalOwed(totalCents: 1000, participantIDs: [1, 2, 3], payerID: 3)
        #expect(owed == [3: 334, 1: 333, 2: 333])
    }

    @Test func oneCentBetweenTwoPeopleGoesToThePayer() {
        let owed = SplitwiseSplitCalculator.equalOwed(totalCents: 1, participantIDs: [1, 2], payerID: 2)
        #expect(owed == [2: 1, 1: 0])
    }

    @Test func alwaysSumsToTheCostAndNobodyIsMoreThanACentApart() {
        for total in 1...250 {
            for count in 2...7 {
                let ids = Array(1...count)
                let owed = SplitwiseSplitCalculator.equalOwed(totalCents: total, participantIDs: ids, payerID: count)
                #expect(owed.values.reduce(0, +) == total)
                #expect((owed.values.max() ?? 0) - (owed.values.min() ?? 0) <= 1)
            }
        }
    }

    @Test func sharesCarryPaidAndOwed() throws {
        let result = SplitwiseSplitCalculator.shares(for: SplitwiseSplitInput(
            totalCents: 1000, participantIDs: [111, 222, 333], payerID: 111, method: .equal
        ))
        let shares = try result.get()
        #expect(shares == [
            SplitwiseShare(userID: 111, paidCents: 1000, owedCents: 334),
            SplitwiseShare(userID: 222, paidCents: 0, owedCents: 333),
            SplitwiseShare(userID: 333, paidCents: 0, owedCents: 333),
        ])
        #expect(shares.map(\.paidCents).reduce(0, +) == 1000)
    }

    @Test func aDifferentPayerPaysItAll() throws {
        let shares = try SplitwiseSplitCalculator.shares(for: SplitwiseSplitInput(
            totalCents: 2500, participantIDs: [111, 222], payerID: 222, method: .equal
        )).get()
        #expect(shares.first { $0.userID == 222 }?.paidCents == 2500)
        #expect(shares.first { $0.userID == 111 }?.paidCents == 0)
        #expect(shares.map(\.owedCents).reduce(0, +) == 2500)
    }
}

@Suite("Splitwise splits: percentages")
struct SplitwisePercentSplitTests {
    private func shares(_ total: Int, _ percents: [Int: String], payer: Int = 1) -> Result<[SplitwiseShare], SplitwiseSplitIssue> {
        SplitwiseSplitCalculator.shares(for: SplitwiseSplitInput(
            totalCents: total, participantIDs: Array(percents.keys.sorted()), payerID: payer, method: .percent, percentText: percents
        ))
    }

    @Test func thirdsOfTenDollarsRoundThenTheLeftoverCentGoesToThePayer() throws {
        let result = try shares(1000, [1: "33.33", 2: "33.33", 3: "33.34"]).get()
        // Floors are 333 / 333 / 333; the one lost cent goes to the payer (user 1).
        #expect(result.map(\.owedCents) == [334, 333, 333])
        #expect(result.map(\.owedCents).reduce(0, +) == 1000)
    }

    @Test func halvesOfAnOddCostGiveTheCentToThePayer() throws {
        let result = try shares(2501, [1: "50", 2: "50"], payer: 2).get()
        #expect(result.first { $0.userID == 2 }?.owedCents == 1251)
        #expect(result.first { $0.userID == 1 }?.owedCents == 1250)
    }

    @Test func aZeroPercentPersonNeverGetsALeftoverCent() throws {
        // Floors are 110 + 222 = 332 of 333. The payer (3) is at 0%, so the cent goes to the next in order: user 1.
        let result = try shares(333, [1: "33.33", 2: "66.67", 3: "0"], payer: 3).get()
        #expect(result.map(\.owedCents) == [111, 222, 0])
        #expect(result.map(\.owedCents).reduce(0, +) == 333)
    }

    @Test func percentagesMustTotalOneHundred() {
        #expect(shares(1000, [1: "33.33", 2: "33.33", 3: "33.33"]) == .failure(.percentMismatch(hundredths: 9999)))
        #expect(shares(1000, [1: "60", 2: "50"]) == .failure(.percentMismatch(hundredths: 11_000)))
    }

    @Test func junkPercentIsInvalid() {
        #expect(shares(1000, [1: "fifty", 2: "50"]) == .failure(.invalidPercent))
        #expect(shares(1000, [1: "33.333", 2: "66.667"]) == .failure(.invalidPercent))
    }

    @Test func everyRoundedSplitSumsToTheCostToTheCent() throws {
        let totals = [1, 7, 99, 100, 101, 999, 1000, 2501, 12_345]
        for total in totals {
            let result = try shares(total, [1: "12.5", 2: "37.5", 3: "33.33", 4: "16.67"], payer: 3).get()
            #expect(result.map(\.owedCents).reduce(0, +) == total, "total \(total)")
        }
    }
}

@Suite("Splitwise splits: exact amounts")
struct SplitwiseExactSplitTests {
    private func shares(_ total: Int, _ text: [Int: String], payer: Int = 1) -> Result<[SplitwiseShare], SplitwiseSplitIssue> {
        SplitwiseSplitCalculator.shares(for: SplitwiseSplitInput(
            totalCents: total, participantIDs: Array(text.keys.sorted()), payerID: payer, method: .exact, exactText: text
        ))
    }

    @Test func amountsThatAddUpAreAccepted() throws {
        let result = try shares(2500, [1: "10", 2: "15.00"]).get()
        #expect(result.map(\.owedCents) == [1000, 1500])
        #expect(result.map(\.paidCents) == [2500, 0])
    }

    @Test func blankMeansZero() throws {
        let result = try shares(2500, [1: "", 2: "25"]).get()
        #expect(result.map(\.owedCents) == [0, 2500])
    }

    @Test func overAndShortAreReportedInCents() {
        #expect(shares(2500, [1: "10", 2: "15.01"]) == .failure(.owedMismatch(difference: 1)))
        #expect(shares(2500, [1: "10", 2: "14.50"]) == .failure(.owedMismatch(difference: -50)))
    }

    @Test func junkAmountIsInvalid() {
        #expect(shares(2500, [1: "ten", 2: "15"]) == .failure(.invalidAmount))
        #expect(shares(2500, [1: "10.123", 2: "15"]) == .failure(.invalidAmount))
    }

    @Test func messagesFormatMoneyThroughTheCaller() {
        let format: (Int) -> String = { "$" + SplitwiseMoney.string(cents: $0) }
        #expect(SplitwiseSplitIssue.owedMismatch(difference: 1).message(format: format) == "Amounts add up to $0.01 too much.")
        #expect(SplitwiseSplitIssue.owedMismatch(difference: -50).message(format: format) == "Amounts are $0.50 short of the total.")
        #expect(SplitwiseSplitIssue.percentMismatch(hundredths: 9999).message(format: format) == "Percentages add up to 99.99%, not 100%.")
        #expect(SplitwiseSplitIssue.percentMismatch(hundredths: 11_000).message(format: format) == "Percentages add up to 110%, not 100%.")
    }
}

@Suite("Splitwise splits: who is in it")
struct SplitwiseParticipantTests {
    @Test func needsAtLeastOneOtherPerson() {
        let result = SplitwiseSplitCalculator.shares(for: SplitwiseSplitInput(
            totalCents: 1000, participantIDs: [1], payerID: 1, method: .equal
        ))
        #expect(result == .failure(.needsAnotherPerson))
    }

    @Test func payerMustBeInTheSplitAndTotalPositive() {
        #expect(SplitwiseSplitCalculator.shares(for: SplitwiseSplitInput(
            totalCents: 1000, participantIDs: [1, 2], payerID: 9, method: .equal
        )) == .failure(.payerNotInSplit))
        #expect(SplitwiseSplitCalculator.shares(for: SplitwiseSplitInput(
            totalCents: 0, participantIDs: [1, 2], payerID: 1, method: .equal
        )) == .failure(.invalidTotal))
    }
}
