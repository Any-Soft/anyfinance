import Foundation
import Testing
@testable import AnyFinance

@Suite("Splitwise client: requests")
struct SplitwiseClientRequestTests {
    @Test func currentUserIsAnAuthenticatedGet() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("get_current_user", fixture: "splitwise_current_user")
        let user = try await rig.client().currentUser()
        #expect(user.id == 111)
        #expect(user.displayName == "Test Person")

        let request = try #require(rig.server.requests("get_current_user").first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "https://secure.splitwise.com/api/v3.0/get_current_user")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(SplitwiseTestData.key)")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.httpBody == nil)
    }

    @Test func groupsHideSplitwisesNonGroupBucket() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("get_groups", fixture: "splitwise_groups")
        let groups = try await rig.client().groups()
        #expect(groups.map(\.id) == [501, 502])
        #expect(groups.first?.members.map(\.id) == [111, 222, 333])
        #expect(!groups.contains { $0.id == SplitwiseGroup.nonGroupID })
    }

    @Test func friendsAndCategoriesDecode() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("get_friends", fixture: "splitwise_friends")
        try rig.server.enqueue("get_categories", fixture: "splitwise_categories")
        let friends = try await rig.client().friends()
        #expect(friends.map(\.displayName) == ["Alex Rivera", "Sam Lee", "Jordan"])
        let categories = try await rig.client().categories()
        #expect(categories.count == 3)
    }

    @Test func friendsOnlyExpenseIsByShares() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("create_expense", fixture: "splitwise_create_ok")
        let request = SplitwiseCreateExpenseRequest(
            costCents: 6830, description: "Din Tai Fung", details: nil,
            date: Date(timeIntervalSince1970: 1_800_000_000), currencyCode: "USD", categoryID: 19,
            shape: .byShares(groupID: 0, shares: [
                SplitwiseShare(userID: 111, paidCents: 6830, owedCents: 3415),
                SplitwiseShare(userID: 222, paidCents: 0, owedCents: 3415),
            ]),
            calendar: splitwiseCalendar("UTC")
        )
        let created = try await rig.client().createExpense(request)
        #expect(created.id == 987_654)
        #expect(created.owedCents(for: 111) == 3415)

        let sent = try #require(rig.server.requests("create_expense").first)
        #expect(sent.httpMethod == "POST")
        #expect(sent.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer \(SplitwiseTestData.key)")
        let body = try SplitwiseRig.json(sent)
        // Flattened keys, never a nested `users` array.
        #expect(body["users"] == nil)
        #expect(body["cost"] as? String == "68.30")
        #expect(body["description"] as? String == "Din Tai Fung")
        #expect(body["currency_code"] as? String == "USD")
        #expect(body["category_id"] as? Int == 19)
        #expect(body["group_id"] as? Int == 0)
        #expect(body["split_equally"] == nil)
        #expect(body["details"] == nil)
        #expect(body["users__0__user_id"] as? Int == 111)
        #expect(body["users__0__paid_share"] as? String == "68.30")
        #expect(body["users__0__owed_share"] as? String == "34.15")
        #expect(body["users__1__user_id"] as? Int == 222)
        #expect(body["users__1__paid_share"] as? String == "0.00")
        #expect(body["users__1__owed_share"] as? String == "34.15")
        #expect(body["date"] as? String == "2027-01-15T12:00:00Z")
    }

    @Test func equalGroupShapeHasNoUserKeys() throws {
        let request = SplitwiseCreateExpenseRequest(
            costCents: 2500, description: "Rent share", details: "note", date: .now, currencyCode: "USD",
            categoryID: nil, shape: .equalGroup(groupID: 501)
        )
        let fields = request.fields
        #expect(fields["split_equally"] == .bool(true))
        #expect(fields["group_id"] == .int(501))
        #expect(fields["cost"] == .string("25.00"))
        #expect(fields["details"] == .string("note"))
        #expect(fields["category_id"] == nil)
        #expect(!fields.keys.contains { $0.hasPrefix("users__") })
        let body = try JSONSerialization.jsonObject(with: request.body()) as? [String: Any]
        #expect(body?["split_equally"] as? Bool == true)
    }

    @Test func equalGroupShapeOnlyWhenTheDocsAllowIt() {
        let shares = [SplitwiseShare(userID: 1, paidCents: 100, owedCents: 50), SplitwiseShare(userID: 2, paidCents: 0, owedCents: 50)]
        func shape(_ group: Int?, _ method: SplitwiseSplitMethod, payer: Int) -> SplitwiseCreateExpenseRequest.Shape {
            SplitwiseCreateExpenseRequest.shape(groupID: group, method: method, payerID: payer, meID: 1, shares: shares)
        }
        #expect(shape(501, .equal, payer: 1) == .equalGroup(groupID: 501))
        // Someone else paid: Splitwise would assume it was me, so send shares.
        #expect(shape(501, .equal, payer: 2) == .byShares(groupID: 501, shares: shares))
        // Exact / percent are by shares.
        #expect(shape(501, .exact, payer: 1) == .byShares(groupID: 501, shares: shares))
        #expect(shape(501, .percent, payer: 1) == .byShares(groupID: 501, shares: shares))
        // Friends only (no group), and the non-group bucket, are group 0 by shares.
        #expect(shape(nil, .equal, payer: 1) == .byShares(groupID: 0, shares: shares))
        #expect(shape(0, .equal, payer: 1) == .byShares(groupID: 0, shares: shares))
    }

    @Test func dateIsNoonLocalOfTheTransactionDayInUTC() {
        // Local midnight, Nov 13, 2026.
        let la = splitwiseCalendar("America/Los_Angeles")
        let tokyo = splitwiseCalendar("Asia/Tokyo")
        let laMidnight = la.date(from: DateComponents(year: 2026, month: 11, day: 13)) ?? .now
        let tokyoMidnight = tokyo.date(from: DateComponents(year: 2026, month: 11, day: 13)) ?? .now
        #expect(SplitwiseDate.string(for: laMidnight, calendar: la) == "2026-11-13T20:00:00Z")
        #expect(SplitwiseDate.string(for: tokyoMidnight, calendar: tokyo) == "2026-11-13T03:00:00Z")
    }
}

@Suite("Splitwise client: answers and errors")
struct SplitwiseClientErrorTests {
    private func request() -> SplitwiseCreateExpenseRequest {
        SplitwiseCreateExpenseRequest(
            costCents: 2500, description: "x", details: nil, date: .now, currencyCode: "USD", categoryID: nil,
            shape: .equalGroup(groupID: 501)
        )
    }

    @Test func create200WithErrorsIsAFailure() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("create_expense", status: 200, fixture: "splitwise_create_errors")
        await #expect(throws: SplitwiseError.rejected([
            "The total of everyone's owed shares ($25.00) is different than the total cost ($25.01)", "cost: is invalid",
        ])) {
            _ = try await rig.client().createExpense(request())
        }
    }

    @Test func create200WithNothingCreatedIsUnreadableNotSuccess() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("create_expense", fixture: "splitwise_create_empty")
        await #expect(throws: SplitwiseError.malformedResponse) { _ = try await rig.client().createExpense(request()) }
    }

    @Test func status401IsAnInvalidKey() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("get_current_user", status: 401, fixture: "splitwise_error_401")
        await #expect(throws: SplitwiseError.unauthorized) { _ = try await rig.client().currentUser() }
    }

    @Test func status400ShowsErrorsBase() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("create_expense", status: 400, fixture: "splitwise_error_400")
        await #expect(throws: SplitwiseError.rejected(["Unrecognized parameter `bad_parameter`"])) {
            _ = try await rig.client().createExpense(request())
        }
    }

    @Test func status403And404AndOthers() async throws {
        let rig = SplitwiseRig()
        rig.server.enqueue("get_groups", status: 403, body: "{}")
        rig.server.enqueue("get_friends", status: 404, body: "{}")
        rig.server.enqueue("get_categories", status: 503, body: "")
        await #expect(throws: SplitwiseError.forbidden) { _ = try await rig.client().groups() }
        await #expect(throws: SplitwiseError.notFound) { _ = try await rig.client().friends() }
        await #expect(throws: SplitwiseError.badStatus(503)) { _ = try await rig.client().categories() }
        // 403 is honest about a possible plan restriction.
        #expect(SplitwiseError.forbidden.errorDescription?.contains("Pro") == true)
    }

    @Test func rateLimitedReadsRetryAfterAndBoundsIt() throws {
        let client = try SplitwiseRig().client()
        func status429(_ header: String?) -> SplitwiseError? {
            do { _ = try client.interpret(status: 429, data: Data(), retryAfter: header); return nil } catch { return error as? SplitwiseError }
        }
        #expect(status429("7") == .rateLimited(retryAfter: 7))
        #expect(status429(nil) == .rateLimited(retryAfter: 5))
        #expect(status429("Wed, 21 Oct 2026 07:28:00 GMT") == .rateLimited(retryAfter: 5))
        #expect(status429("9999") == .rateLimited(retryAfter: 30))
        #expect(status429("0") == .rateLimited(retryAfter: 1))
        #expect(SplitwiseError.rateLimited(retryAfter: 7).errorDescription?.contains("Try again in about 7 seconds") == true)
    }

    @Test func aGetRetriesOnceAfterAShortBackoff() async throws {
        let rig = SplitwiseRig()
        rig.server.enqueue("get_groups", status: 429, body: "{}", headers: ["Retry-After": "3"])
        try rig.server.enqueue("get_groups", fixture: "splitwise_groups")
        let groups = try await rig.client().groups()
        #expect(groups.count == 2)
        #expect(rig.sleeps.seconds == [3])
        #expect(rig.server.requests("get_groups").count == 2)
    }

    @Test func aSecondRateLimitIsReportedNotLooped() async throws {
        let rig = SplitwiseRig()
        rig.server.enqueue("get_groups", status: 429, body: "{}", headers: ["Retry-After": "2"])
        rig.server.enqueue("get_groups", status: 429, body: "{}", headers: ["Retry-After": "2"])
        await #expect(throws: SplitwiseError.rateLimited(retryAfter: 2)) { _ = try await rig.client().groups() }
        #expect(rig.server.requests("get_groups").count == 2)
    }

    @Test func aLongRetryAfterIsNotWaitedOut() async throws {
        let rig = SplitwiseRig()
        rig.server.enqueue("get_groups", status: 429, body: "{}", headers: ["Retry-After": "30"])
        await #expect(throws: SplitwiseError.rateLimited(retryAfter: 30)) { _ = try await rig.client().groups() }
        #expect(rig.server.requests("get_groups").count == 1)
        #expect(rig.sleeps.seconds.isEmpty)
    }

    @Test func aPostIsNeverRetriedSoNoDuplicateExpense() async throws {
        let rig = SplitwiseRig()
        rig.server.enqueue("create_expense", status: 429, body: "{}", headers: ["Retry-After": "1"])
        try rig.server.enqueue("create_expense", fixture: "splitwise_create_ok")
        await #expect(throws: SplitwiseError.rateLimited(retryAfter: 1)) { _ = try await rig.client().createExpense(request()) }
        #expect(rig.server.requests("create_expense").count == 1)
    }

    @Test func offlineIsANetworkError() async throws {
        let rig = SplitwiseRig()
        rig.server.failure = URLError(.notConnectedToInternet)
        await #expect(throws: SplitwiseError.network) { _ = try await rig.client().currentUser() }
        await #expect(throws: SplitwiseError.network) { _ = try await rig.client().createExpense(request()) }
    }

    @Test func deleteSucceedsOnlyWhenSuccessIsTrue() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("delete_expense/987654", fixture: "splitwise_delete_ok")
        let outcome = try await rig.client().deleteExpense(id: 987_654)
        #expect(outcome == .deleted)
        let sent = try #require(rig.server.requests("delete_expense/987654").first)
        #expect(sent.httpMethod == "POST")
        #expect(sent.httpBody == nil)
        #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer \(SplitwiseTestData.key)")
    }

    @Test func deleteSuccessFalseIsAFailureUnlessItIsAlreadyGone() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("delete_expense/1", fixture: "splitwise_delete_failed")
        try rig.server.enqueue("delete_expense/2", fixture: "splitwise_delete_gone")
        rig.server.enqueue("delete_expense/3", status: 404, body: "{}")
        rig.server.enqueue("delete_expense/4", status: 200, body: "{}")
        await #expect(throws: SplitwiseError.rejected(["You can't delete this expense"])) {
            _ = try await rig.client().deleteExpense(id: 1)
        }
        #expect(try await rig.client().deleteExpense(id: 2) == .alreadyDeleted)
        #expect(try await rig.client().deleteExpense(id: 3) == .alreadyDeleted)
        // A 200 without `success: true` is not a success.
        await #expect(throws: SplitwiseError.rejected([])) { _ = try await rig.client().deleteExpense(id: 4) }
    }

    @Test func deleteUnauthorizedStaysUnauthorized() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("delete_expense/9", status: 401, fixture: "splitwise_error_401")
        await #expect(throws: SplitwiseError.unauthorized) { _ = try await rig.client().deleteExpense(id: 9) }
    }
}

@Suite("Splitwise: the key never leaks")
struct SplitwiseKeySecrecyTests {
    @Test func keyPrintsRedacted() throws {
        let key = try #require(SplitwiseAPIKey(SplitwiseTestData.key))
        #expect(!"\(key)".contains(SplitwiseTestData.key))
        #expect(!String(reflecting: key).contains(SplitwiseTestData.key))
        var dumped = ""
        dump(key, to: &dumped)
        #expect(!dumped.contains(SplitwiseTestData.key))
        // The client holds one too.
        var clientDump = ""
        dump(try SplitwiseRig().client(), to: &clientDump)
        #expect(!clientDump.contains(SplitwiseTestData.key))
    }

    @Test func keyRejectsWhitespaceAndControlCharacters() {
        #expect(SplitwiseAPIKey("") == nil)
        #expect(SplitwiseAPIKey("   ") == nil)
        #expect(SplitwiseAPIKey("two words") == nil)
        #expect(SplitwiseAPIKey("abc\nX-Evil: 1") == nil)
        #expect(SplitwiseAPIKey("  abc123  ")?.reveal() == "abc123")
    }

    @Test func noErrorMessageEmbedsTheKey() {
        let errors: [SplitwiseError] = [
            .notConnected, .unauthorized, .forbidden, .notFound, .rateLimited(retryAfter: 5), .rejected(["bad"]),
            .network, .malformedResponse, .badStatus(500), .storageFailed,
        ]
        for error in errors { #expect(error.errorDescription?.contains(SplitwiseTestData.key) == false) }
    }

    @Test func aServerMessageEchoingTheKeyIsRedacted() async throws {
        let rig = SplitwiseRig()
        rig.server.enqueue(
            "create_expense", status: 400,
            body: "{\"errors\":{\"base\":[\"bad token \(SplitwiseTestData.key) given\"]}}"
        )
        let request = SplitwiseCreateExpenseRequest(
            costCents: 100, description: "x", details: nil, date: .now, currencyCode: "USD", categoryID: nil,
            shape: .equalGroup(groupID: 501)
        )
        do {
            _ = try await rig.client().createExpense(request)
            Issue.record("expected a failure")
        } catch {
            let text = (error as? LocalizedError)?.errorDescription ?? ""
            #expect(!text.contains(SplitwiseTestData.key))
            #expect(text.contains("•••"))
        }
    }

    @Test func theCategoryDefaultNeverPicksAParentAndLooksUpByName() throws {
        let categories = try JSONDecoder().decode(
            [String: [SplitwiseCategory]].self, from: Fixture.data("splitwise_categories")
        )["categories"] ?? []
        // "Other" under "General" (19), not Utilities' "Other" (9) or Food's (16).
        #expect(SplitwiseCategory.defaultSubcategoryID(in: categories) == 19)
        #expect(!categories.map(\.id).contains(19))

        let withoutGeneral = categories.filter { $0.name != "General" }
        #expect(SplitwiseCategory.defaultSubcategoryID(in: withoutGeneral) == 9)
        #expect(SplitwiseCategory.defaultSubcategoryID(in: []) == nil)
    }

    @Test func namesFallBackToFirstNameThenEmail() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("get_current_user", fixture: "splitwise_current_user_first_only")
        #expect(try await rig.client().currentUser().displayName == "Test")
        rig.server.enqueue("get_current_user", status: 200, body: "{\"user\":{\"id\":5,\"first_name\":null,\"last_name\":null,\"email\":\"a@example.invalid\"}}")
        #expect(try await rig.client().currentUser().displayName == "a@example.invalid")
    }
}
