import Foundation
import Testing
@testable import AnyFinance

// "Recent" in the Add to Splitwise pickers: derived from the local link history, never stored separately.
// Every person here is fictional.

private let enUS = Locale(identifier: "en_US")

private func link(
    _ transaction: String, friends: [Int] = [], group: Int? = nil, at seconds: TimeInterval, manual: Bool = false
) -> SplitwiseLink {
    SplitwiseLink(
        transactionID: TransactionID(transaction), expenseID: manual ? 0 : 9_000, groupID: group, friendIDs: friends,
        myOwedCents: 0, currencyCode: "USD", createdAt: TestData.t0.addingTimeInterval(seconds), isManual: manual
    )
}

@Suite("Splitwise recent choices")
struct SplitwiseRecentsTests {
    private let people = [
        SplitwisePerson(id: 2, firstName: "Alex", lastName: "Rivera"),
        SplitwisePerson(id: 3, firstName: "Sam", lastName: "Lee"),
        SplitwisePerson(id: 4, firstName: "Jordan", lastName: "Park"),
        SplitwisePerson(id: 5, firstName: "Casey", lastName: "Nguyen"),
    ]

    private func sections(
        _ links: [SplitwiseLink], query: String = "", limit: Int = SplitwiseRecents.limit
    ) -> (recent: [String], others: [String]) {
        let result = SplitwiseRecents.sections(
            people, id: \.id, name: \.displayName,
            lastUsed: SplitwiseRecents.lastFriendSplits(in: links, excluding: 1), query: query, limit: limit
        )
        return (result.recent.map(\.displayName), result.others.map(\.displayName))
    }

    @Test func newestSplitComesFirstThenEveryoneElseByName() {
        let result = sections([link("a", friends: [3], at: 10), link("b", friends: [4], at: 20)])
        #expect(result.recent == ["Jordan Park", "Sam Lee"])
        #expect(result.others == ["Alex Rivera", "Casey Nguyen"])
    }

    @Test func aPersonAppearsOnceAtTheirMostRecentSplit() {
        let result = sections([
            link("a", friends: [3], at: 30), link("b", friends: [4], at: 20), link("c", friends: [3, 2], at: 10),
        ])
        #expect(result.recent == ["Sam Lee", "Jordan Park", "Alex Rivera"])
        #expect(result.others == ["Casey Nguyen"])
    }

    @Test func peopleFromTheSameExpenseAreInNameOrder() {
        let result = sections([link("a", friends: [4, 3, 2], at: 10)])
        #expect(result.recent == ["Alex Rivera", "Jordan Park", "Sam Lee"])
    }

    @Test func linkOrderDoesNotMatterOnlyDates() {
        let links = [link("a", friends: [2], at: 5), link("b", friends: [5], at: 50), link("c", friends: [4], at: 25)]
        #expect(sections(links).recent == sections(links.reversed()).recent)
        #expect(sections(links).recent == ["Casey Nguyen", "Jordan Park", "Alex Rivera"])
    }

    @Test func manualGroupAndOwnEntriesAreIgnored() {
        let links = [
            link("manual", friends: [2], at: 90, manual: true),
            link("group", group: 101, at: 80),
            link("me", friends: [1, 3], at: 10),
        ]
        #expect(SplitwiseRecents.lastFriendSplits(in: links, excluding: 1).keys.sorted() == [3])
        #expect(sections(links).recent == ["Sam Lee"])
    }

    @Test func unknownOrRemovedFriendsNeverAppear() {
        let result = sections([link("a", friends: [999], at: 50), link("b", friends: [2], at: 10)])
        #expect(result.recent == ["Alex Rivera"])
        #expect(result.others == ["Casey Nguyen", "Jordan Park", "Sam Lee"])
    }

    @Test func noHistoryMeansNoRecentAndAnAlphabeticalList() {
        let result = sections([])
        #expect(result.recent.isEmpty)
        #expect(result.others == ["Alex Rivera", "Casey Nguyen", "Jordan Park", "Sam Lee"])
    }

    @Test func recentIsCappedAndTheRestFallBackToTheAlphabeticalList() {
        let links = [
            link("a", friends: [2], at: 10), link("b", friends: [3], at: 20), link("c", friends: [4], at: 30),
        ]
        let result = sections(links, limit: 2)
        #expect(result.recent == ["Jordan Park", "Sam Lee"])
        #expect(result.others == ["Alex Rivera", "Casey Nguyen"])
    }

    @Test func searchFiltersBothPartsWithoutMovingAnyone() {
        let links = [link("a", friends: [3], at: 10)]
        let sam = sections(links, query: " sam ")
        #expect(sam.recent == ["Sam Lee"])
        #expect(sam.others.isEmpty)
        let casey = sections(links, query: "casey")
        #expect(casey.recent.isEmpty)
        #expect(casey.others == ["Casey Nguyen"])
        let none = sections(links, query: "zzz")
        #expect(none.recent.isEmpty && none.others.isEmpty)
    }

    @Test func groupsUseTheStoredGroupOnly() {
        let links = [
            link("a", group: 101, at: 10), link("b", group: 102, at: 20), link("c", friends: [2], at: 30),
            link("d", group: 103, at: 40, manual: true),
        ]
        let dates = SplitwiseRecents.lastGroupSplits(in: links)
        #expect(dates.keys.sorted() == [101, 102])
        let groups = [
            SplitwiseGroup(id: 101, name: "Apartment", members: []), SplitwiseGroup(id: 102, name: "Weekend trip", members: []),
            SplitwiseGroup(id: 104, name: "Book club", members: []),
        ]
        let result = SplitwiseRecents.sections(groups, id: \.id, name: \.name, lastUsed: dates)
        #expect(result.recent.map(\.name) == ["Weekend trip", "Apartment"])
        #expect(result.others.map(\.name) == ["Book club"])
        #expect(result.all.count == 3)
    }
}

@MainActor
@Suite("Add to Splitwise recent people")
struct SplitwiseSheetRecentsTests {
    private func make(links: [SplitwiseLink]) async throws -> SplitwiseSheetModel {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        try rig.server.enqueue("get_groups", fixture: "splitwise_groups")
        try rig.server.enqueue("get_friends", fixture: "splitwise_friends")
        try rig.server.enqueue("get_categories", fixture: "splitwise_categories")
        let model = SplitwiseSheetModel(
            transactionID: "tx-1", merchant: "Din Tai Fung", amount: Decimal(string: "-68.30") ?? 0, currencyCode: "USD",
            date: TestData.t0, controller: controller, recentLinks: links, onCreated: { _ in },
            now: { TestData.t0 }, locale: enUS, calendar: splitwiseCalendar("UTC")
        )
        await model.load()
        return model
    }

    @Test func theExpenseDateUsesTheModelsLocaleAndTimeZone() async throws {
        // 2027-01-15 08:00 UTC, shown on the injected UTC calendar whatever the device's time zone is.
        let model = try await make(links: [])
        #expect(model.dateText == "Jan 15, 2027")
    }

    @Test func withoutHistoryFriendsAreOneAlphabeticalList() async throws {
        let model = try await make(links: [])
        #expect(model.friendSections.recent.isEmpty)
        #expect(model.friendSections.others.map(\.displayName) == ["Alex Rivera", "Jordan", "Sam Lee"])
        #expect(model.groupSections.recent.isEmpty)
    }

    @Test func recentPeopleLeadAndNobodyIsListedTwice() async throws {
        let model = try await make(links: [
            link("a", friends: [SplitwiseTestData.alexID, SplitwiseTestData.samID], at: 10),
            link("b", friends: [SplitwiseTestData.samID], at: 20),
            // Never the current user, never someone who is no longer a friend, never a manual mark.
            link("c", friends: [SplitwiseTestData.meID, 987], at: 30),
            link("d", friends: [444], at: 40, manual: true),
        ])
        #expect(model.friendSections.recent.map(\.displayName) == ["Sam Lee", "Alex Rivera"])
        #expect(model.friendSections.others.map(\.displayName) == ["Jordan"])
        #expect(model.visibleFriends.map(\.id) == [SplitwiseTestData.samID, SplitwiseTestData.alexID, 444])
    }

    @Test func searchAppliesToRecentAndTheRest() async throws {
        let model = try await make(links: [link("a", friends: [SplitwiseTestData.samID], at: 10)])
        model.query = "sam"
        #expect(model.friendSections.recent.map(\.displayName) == ["Sam Lee"])
        #expect(model.friendSections.others.isEmpty)
        model.query = "jordan"
        #expect(model.friendSections.recent.isEmpty)
        #expect(model.friendSections.others.map(\.displayName) == ["Jordan"])
    }

    @Test func aGroupExpenseMakesTheGroupRecentButNotItsMembers() async throws {
        let model = try await make(links: [link("a", group: 502, at: 10)])
        #expect(model.groupSections.recent.map(\.name) == ["Trip"])
        #expect(model.groupSections.others.map(\.name) == ["Apartment"])
        #expect(model.friendSections.recent.isEmpty)
    }

    @Test func demoShowsTheDinnerFriendAsRecentAndNewSplitsMoveToTheTop() async throws {
        let today = Date()
        let snapshot = MockData.snapshot(now: today)
        let store = FinanceStore(snapshot: snapshot)
        // New expenses are stamped after every demo transaction.
        let viewModel = TransactionsViewModel(
            store: store, appState: AppState(), splitwise: PreviewSplitwise.connected(),
            now: { today.addingTimeInterval(86_400) }, locale: enUS
        )
        let marked = Set(snapshot.splitwiseLinks.map(\.transactionID))
        let open = snapshot.transactions.filter { !marked.contains($0.id) && $0.kind == .regular && $0.amount < 0 }
        try #require(open.count >= 2)

        let first = try #require(viewModel.beginSplitwiseAdd(open[0].id))
        await first.load()
        #expect(first.friendSections.recent.map(\.displayName) == ["Alex Rivera"])
        #expect(first.friendSections.others.map(\.displayName) == ["Jordan Park", "Sam Lee"])

        first.toggleFriend(3)
        #expect(await first.submit())
        let second = try #require(viewModel.beginSplitwiseAdd(open[1].id))
        await second.load()
        #expect(second.friendSections.recent.map(\.displayName) == ["Sam Lee", "Alex Rivera"])
        #expect(second.friendSections.others.map(\.displayName) == ["Jordan Park"])
    }
}
