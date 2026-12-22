import Foundation
import Testing
@testable import AnyFinance

@Suite("SimpleFIN parser")
struct SimpleFINParserTests {
    private func decimal(_ cents: Int) -> Decimal { Decimal(cents) / 100 }

    @Test func parsesV1AccountSet() throws {
        let set = try Fixture.accountSet("simplefin_v1_basic")
        #expect(set.protocolVersion == 1)

        // errors[] are sanitized (the newline in the fixture is gone).
        #expect(set.messages.map(\.message) == ["Example Bank: sign-in needs attention please re-authenticate"])
        #expect(set.messages.first?.code == nil)

        #expect(set.accounts.count == 2)
        let checking = set.accounts[0]
        #expect(checking.id == "ACT-1001")
        #expect(checking.name == "Everyday Checking")
        #expect(checking.currency == "USD")
        #expect(checking.balance == decimal(123_456))
        #expect(checking.availableBalance == decimal(120_000))
        #expect(checking.balanceDate == Date(timeIntervalSince1970: 1_767_225_600))
        #expect(checking.institution?.key == "examplebank.example")
        #expect(checking.institution?.name == "Example Bank")
        #expect(checking.institution?.sfinURL == "https://sfin.examplebank.example")
        #expect(checking.institution?.url == "https://www.examplebank.example")

        #expect(checking.transactions.count == 3)
        let first = checking.transactions[0]
        #expect(first.id == "TX-1")
        #expect(first.amount == decimal(-3345))
        #expect(first.posted == Date(timeIntervalSince1970: 1_767_139_200))
        #expect(first.transactedAt == Date(timeIntervalSince1970: 1_767_052_800))
        #expect(first.pending == false)
        #expect(checking.transactions[1].amount == decimal(285_000))

        // posted: 0 means "no date yet"; pending: true; `extra` is ignored.
        let pending = checking.transactions[2]
        #expect(pending.posted == nil)
        #expect(pending.pending == true)
        #expect(pending.amount == decimal(-675))
        #expect(pending.transactedAt != nil)

        let card = set.accounts[1]
        #expect(card.balance == decimal(-41_219))
        #expect(card.availableBalance == nil)
        #expect(card.transactions.first?.pending == false)
    }

    @Test func parsesV2ConnectionsAndErrlist() throws {
        let set = try Fixture.accountSet("simplefin_v2_basic")
        #expect(set.protocolVersion == 2)

        #expect(set.messages.count == 2)
        #expect(set.messages[0].code == "gen.auth")
        #expect(set.messages[0].message == "Sign-in required for Example Credit Union")   // BEL stripped
        #expect(set.messages[0].connectionID == "CONN-1")
        #expect(set.messages[0].accountID == nil)
        #expect(set.messages[1].accountID == "ACT-2001")

        let account = try #require(set.accounts.first)
        #expect(account.id == "ACT-2001")
        #expect(account.connectionID == "CONN-1")
        #expect(account.institution?.key == "CONN-1")
        #expect(account.institution?.name == "Example Credit Union")
        #expect(account.institution?.domain == "examplecredit.example")
        #expect(account.institution?.url == "https://www.examplecredit.example")
        #expect(account.institution?.sfinURL == "https://sfin.examplecredit.example")
        #expect(account.balance == Decimal(string: "5000.10"))

        #expect(account.transactions.count == 2)
        #expect(account.transactions[1].pending == true)
        #expect(account.transactions[1].posted == nil)
    }

    @Test func amountsAreExactDecimalsNotDoubles() throws {
        let json = """
        {"accounts":[{"id":"a","name":"n","currency":"USD","balance":"0.10",
          "transactions":[{"id":"t","amount":"123456789.123456","description":"d"}]}]}
        """
        let set = try SimpleFINParser.parse(Data(json.utf8))
        let expected = try #require(Decimal(string: "123456789.123456"))
        #expect(set.accounts[0].transactions[0].amount == expected)
        #expect(set.accounts[0].balance == Decimal(1) / 10)
    }

    @Test func plainJSONNumbersAreToleratedAsAFallback() throws {
        let json = #"{"accounts":[{"id":"a","name":"n","currency":"USD","balance":10.5,"balance-date":"1767225600","transactions":[{"id":7,"amount":-33.45,"description":"d","pending":"true"}]}]}"#
        let set = try SimpleFINParser.parse(Data(json.utf8))
        #expect(set.accounts[0].balance == Decimal(105) / 10)
        #expect(set.accounts[0].balanceDate == Date(timeIntervalSince1970: 1_767_225_600))
        #expect(set.accounts[0].transactions[0].id == "7")
        #expect(set.accounts[0].transactions[0].amount == Decimal(-3345) / 100)
        #expect(set.accounts[0].transactions[0].pending == true)
    }

    @Test func malformedAmountsAndBodiesFail() {
        let badAmount = #"{"accounts":[{"id":"a","name":"n","currency":"USD","balance":"12abc"}]}"#
        #expect(throws: SimpleFINFetchError.malformedResponse) { try SimpleFINParser.parse(Data(badAmount.utf8)) }
        #expect(throws: SimpleFINFetchError.malformedResponse) { try SimpleFINParser.parse(Data("<html>".utf8)) }
        #expect(throws: SimpleFINFetchError.malformedResponse) { try SimpleFINParser.parse(Data()) }
        let missingID = #"{"accounts":[{"name":"n","balance":"1"}]}"#
        #expect(throws: SimpleFINFetchError.malformedResponse) { try SimpleFINParser.parse(Data(missingID.utf8)) }
    }

    @Test func emptyAccountSetIsFine() throws {
        let set = try SimpleFINParser.parse(Data(#"{"errors":[],"accounts":[]}"#.utf8))
        #expect(set.accounts.isEmpty)
        #expect(set.messages.isEmpty)
        #expect(set.protocolVersion == 1)
    }

    @Test func serverMessagesAreSanitizedBeforeAnyUIUse() throws {
        let json = #"{"errors":["Login failed at https://TESTUSER:TESTPASS@bank.example/login\nTry again"],"accounts":[]}"#
        let set = try SimpleFINParser.parse(Data(json.utf8))
        #expect(set.messages.first?.message == "Login failed at [link] Try again")
    }
}
