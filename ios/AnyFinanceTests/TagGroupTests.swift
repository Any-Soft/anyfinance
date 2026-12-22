import Foundation
import Testing
@testable import AnyFinance

// Milestone 4: many tags per transaction, tag groups, honest reporting, the picker, and the migration from one
// category per transaction. Pure logic runs against `FinanceStore` / view models; persistence against an in-memory
// SwiftData store. Nothing here touches the network.

@MainActor
enum TagFixture {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()
    static let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 13, hour: 12)) ?? Date()
    static let posted = calendar.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 9)) ?? Date()
    static var month: DateInterval { calendar.dateInterval(of: .month, for: now) ?? DateInterval(start: now, duration: 1) }

    static let dining = Category(id: "dining", name: "Dining", color: .pink, emoji: "🍔", groupID: "food")
    static let coffee = Category(id: "coffee", name: "Coffee", color: .gold, emoji: "☕️", groupID: "food")
    static let transport = Category(id: "transport", name: "Transport", color: .orange, emoji: "🚌", groupID: "everyday")
    static let gifts = Category(id: "gifts", name: "Gifts", color: .blue, emoji: "🎁")
    static let categories = [dining, coffee, transport, gifts]
    static let groups = [
        TagGroup(id: "food", name: "Food & drink", sortOrder: 0),
        TagGroup(id: "everyday", name: "Everyday", sortOrder: 1),
        TagGroup(id: "later", name: "Later", sortOrder: 2),
    ]

    static func tx(
        _ id: String, _ dollars: Decimal, tags: [CategoryID] = [], source: CategorySource = .manual,
        kind: TransactionKind = .regular, merchant: String? = nil, description: String? = nil
    ) -> Transaction {
        Transaction(
            simplefinId: id, accountID: "ACT-1", amount: -dollars, currencyCode: "USD", postedDate: posted,
            isPending: false, merchant: merchant ?? "Merchant \(id)", originalDescription: description ?? "DESC \(id)",
            tags: tags.map { TaggedAssignment(tagID: $0, source: source) }, kind: kind
        )
    }

    static let account = Account(
        simplefinId: "ACT-1", name: "Checking", institution: nil, type: .checking, currencyCode: "USD",
        balance: 100, availableBalance: nil, creditLimit: nil, balanceDate: now
    )

    static func store(_ transactions: [Transaction]) -> FinanceStore {
        FinanceStore(snapshot: MockData.Snapshot(
            categories: categories, groups: groups, accounts: [account], transactions: transactions, netWorthHistory: []
        ))
    }

    /// 42 dollars of real spending, tagged so that the tag rows add up to 72.
    static let spending: [Transaction] = [
        tx("t1", 10, tags: ["dining", "coffee"]),          // both tags in Food & drink: counts once in the group
        tx("t2", 20, tags: ["dining", "transport"]),       // two groups: full amount in each
        tx("t3", 5, tags: ["gifts"]),                      // ungrouped tag
        tx("t4", 7),                                       // no tags
        tx("income", -3000, tags: ["gifts"], kind: .income), // not spending
    ]
}

@MainActor
@Suite("Multi-tag transactions")
struct MultiTagTransactionTests {
    @Test func aTransactionHoldsSeveralTagsInOrder() {
        let transaction = TagFixture.tx("a", 5, tags: ["dining", "coffee", "gifts"])
        #expect(transaction.tagIDs == ["dining", "coffee", "gifts"])
        #expect(transaction.primaryTagID == "dining")
        #expect(transaction.categoryID == "dining")
    }

    @Test func theSingleTagInitStillMakesOneTag() {
        let manual = Transaction(
            simplefinId: "m", accountID: "A", amount: -1, currencyCode: "USD", postedDate: TagFixture.now, isPending: false,
            merchant: "M", originalDescription: "M", categoryID: "dining", categorySource: .manual, kind: .regular
        )
        #expect(manual.tags == [TaggedAssignment(tagID: "dining", source: .manual)])
        #expect(manual.tagSource == .manual)
        let cleared = Transaction(
            simplefinId: "c", accountID: "A", amount: -1, currencyCode: "USD", postedDate: TagFixture.now, isPending: false,
            merchant: "M", originalDescription: "M", categorySource: .manual, kind: .regular
        )
        #expect(cleared.tags.isEmpty)
        #expect(cleared.tagSource == .manual)                  // "No tags" chosen by the user is still a lock
    }

    @Test func theSourceOfASetIsManualAsSoonAsAnyTagIsManual() {
        var transaction = TagFixture.tx("a", 5)
        transaction.tags = [
            TaggedAssignment(tagID: "dining", source: .suggestion),
            TaggedAssignment(tagID: "coffee", source: .manual),
        ]
        #expect(transaction.tagSource == .manual)
        #expect(transaction.primaryTagID == "coffee")          // first manual tag, else first
        #expect(!transaction.isSuggested)

        let suggested = TagFixture.tx("b", 5, tags: ["dining", "coffee"], source: .suggestion)
        #expect(suggested.tagSource == .suggestion)
        #expect(suggested.isSuggested)
        #expect(!TagFixture.tx("c", 5).isSuggested)
    }

    @Test func manualAndAutomaticSetsReplaceTheWholeSetAndDeduplicate() {
        var transaction = TagFixture.tx("a", 5, tags: ["gifts"], source: .rule)
        transaction.setManualTags(["dining", "dining", "coffee"])
        #expect(transaction.tagIDs == ["dining", "coffee"])
        #expect(transaction.tagsAreUserSet)
        transaction.setAutomaticTags(["gifts"], source: .memory)
        #expect(transaction.tagSource == .memory)
        #expect(!transaction.tagsAreUserSet)
    }

    @Test func policyKeepsManualSetsOutOfAutomationsReach() {
        #expect(!CategoryPolicy.memoryMayApply(hasTags: true, source: .manual))
        #expect(!CategoryPolicy.memoryMayApply(hasTags: false, source: .manual))        // a locked "No tags"
        #expect(CategoryPolicy.memoryMayApply(hasTags: false, source: nil))
        #expect(CategoryPolicy.memoryMayApply(hasTags: true, source: .suggestion))
        #expect(CategoryPolicy.memoryMayApply(hasTags: true, source: .memory))
        #expect(!CategoryPolicy.memoryMayApply(hasTags: true, source: .provider))
        #expect(!CategoryPolicy.memoryMayApply(hasTags: true, source: .rule))
        #expect(CategoryPolicy.suggestionMayApply(hasTags: false, source: nil))
        #expect(!CategoryPolicy.suggestionMayApply(hasTags: true, source: .suggestion))   // AI only fills untagged rows
        #expect(!CategoryPolicy.suggestionMayApply(hasTags: false, source: .manual))
    }
}

@MainActor
@Suite("Honest spending totals")
struct SpendingByTagAndGroupTests {
    @Test func aTransactionCountsInFullUnderEachOfItsTags() {
        let totals = SpendingMath.byTag(TagFixture.spending, in: TagFixture.month)
        let byID = Dictionary(totals.map { ($0.tagID, $0.amount) }, uniquingKeysWith: { first, _ in first })
        #expect(byID["dining"] == 30)
        #expect(byID["coffee"] == 10)
        #expect(byID["transport"] == 20)
        #expect(byID["gifts"] == 5)                             // income is not spending
        #expect(byID[nil] == 7)
        #expect(totals.map(\.amount) == totals.map(\.amount).sorted(by: >))
    }

    @Test func theTrueTotalComesFromTransactionsNotFromTagRows() {
        let total = SpendingMath.total(TagFixture.spending, in: TagFixture.month)
        let tagRows = SpendingMath.byTag(TagFixture.spending, in: TagFixture.month).reduce(Decimal.zero) { $0 + $1.amount }
        #expect(total == 42)
        #expect(tagRows == 72)                                  // overlapping rows: never a total
        #expect(tagRows != total)
    }

    @Test func aTransactionCountsOncePerGroupAndInEachGroupItTouches() {
        let totals = SpendingMath.byGroup(TagFixture.spending, categories: TagFixture.categories, in: TagFixture.month)
        let byID = Dictionary(totals.map { ($0.groupID, $0.amount) }, uniquingKeysWith: { first, _ in first })
        #expect(byID["food"] == 30)                              // t1 (10, two food tags: once) + t2 (20)
        #expect(byID["everyday"] == 20)                          // t2 again, in full
        #expect(byID[nil] == 5)                                  // ungrouped bucket (Gifts), once
        #expect(byID["later"] == nil)                            // no spend, no row
    }

    @Test func twoTagsInOneGroupNeverDoubleCountInThatGroup() {
        let only = [TagFixture.tx("x", 10, tags: ["dining", "coffee"])]
        let totals = SpendingMath.byGroup(only, categories: TagFixture.categories, in: TagFixture.month)
        #expect(totals.count == 1)
        #expect(totals.first?.amount == 10)
        let tags = SpendingMath.byTag(only, in: TagFixture.month)
        #expect(tags.map(\.amount) == [10, 10])                  // but in full under each tag
    }

    @Test func dashboardShowsTopTagsOrTopGroupsAndKeepsTheModeInAppState() {
        let store = TagFixture.store(TagFixture.spending)
        let appState = AppState()
        appState.spendingMetric = .spending
        let viewModel = DashboardViewModel(
            store: store, appState: appState, now: { TagFixture.now }, calendar: TagFixture.calendar,
            locale: Locale(identifier: "en_US")
        )
        #expect(viewModel.topMode == .tags)                      // default
        #expect(viewModel.topTags.map(\.name) == ["Dining", "Transport", "Coffee", "No tags", "Gifts"])
        #expect(viewModel.topTags.first?.amount == 30)

        viewModel.topMode = .groups
        #expect(appState.topSpendMode == .groups)                // survives a fold
        #expect(viewModel.canShowGroups)
        #expect(viewModel.topGroups.map(\.name) == ["Food & drink", "Everyday", "Ungrouped"])
        #expect(viewModel.topGroups.map(\.amount) == [30, 20, 5])
    }
}

@MainActor
@Suite("Tags screen and groups")
struct TagsScreenTests {
    private func makeViewModel(_ transactions: [Transaction] = TagFixture.spending) -> (TagsViewModel, FinanceStore, AppState) {
        let store = TagFixture.store(transactions)
        let appState = AppState()
        let viewModel = TagsViewModel(
            store: store, appState: appState, now: { TagFixture.now }, calendar: TagFixture.calendar,
            locale: Locale(identifier: "en_US")
        )
        return (viewModel, store, appState)
    }

    @Test func tagsListUnderTheirGroupsWithUngroupedLastAndTheTotalIsTrue() {
        let (viewModel, _, _) = makeViewModel()
        #expect(viewModel.sections.map(\.title) == ["Food & drink", "Everyday", "Later", "Ungrouped"])
        #expect(viewModel.sections[0].rows.map(\.name) == ["Dining", "Coffee"])        // ranked by spend inside a group
        #expect(viewModel.sections[0].spent == 30)                                       // once per transaction
        #expect(viewModel.sections[1].rows.map(\.name) == ["Transport"])
        #expect(viewModel.sections[2].rows.isEmpty)                                      // an empty group stays visible
        #expect(viewModel.sections[3].rows.map(\.name) == ["Gifts"])
        #expect(viewModel.totalSpent == 42)                                              // from transactions, not from rows
        #expect(viewModel.untaggedRow?.amount == 7)
        // Section amounts overlap, so nothing here is allowed to add them up to the total.
        #expect(viewModel.sections.reduce(Decimal.zero) { $0 + $1.spent } != viewModel.totalSpent)
    }

    @Test func withoutGroupsEveryTagIsUngrouped() {
        let store = FinanceStore(snapshot: MockData.Snapshot(
            categories: TagFixture.categories.map { var tag = $0; tag.groupID = nil; return tag }, groups: [],
            accounts: [TagFixture.account], transactions: TagFixture.spending, netWorthHistory: []
        ))
        let viewModel = TagsViewModel(store: store, appState: AppState(), now: { TagFixture.now }, calendar: TagFixture.calendar)
        #expect(viewModel.sections.map(\.title) == ["Ungrouped"])
        #expect(viewModel.sections[0].rows.count == 4)
        #expect(!viewModel.hasGroups)
    }

    @Test func groupsCanBeCreatedRenamedReorderedAndDeleted() {
        let (viewModel, store, _) = makeViewModel()
        #expect(viewModel.saveGroup(name: "  Fun  ", as: .new))
        #expect(store.groups.map(\.name) == ["Food & drink", "Everyday", "Later", "Fun"])
        #expect(!viewModel.saveGroup(name: "   ", as: .new))                             // blank is rejected

        #expect(viewModel.saveGroup(name: "Eats", as: .rename("food")))
        #expect(store.group("food")?.name == "Eats")
        #expect(!viewModel.saveGroup(name: "", as: .rename("food")))
        #expect(store.group("food")?.name == "Eats")

        // Drag "Fun" (index 3) to the top, like List.onMove.
        viewModel.moveGroups(from: IndexSet(integer: 3), to: 0)
        #expect(viewModel.groupChoices.map(\.name) == ["Fun", "Eats", "Everyday", "Later"])
        #expect(viewModel.groupChoices.map(\.sortOrder) == [0, 1, 2, 3])
        // Drag "Fun" (now 0) below "Everyday": destination is an index in the original order.
        viewModel.moveGroups(from: IndexSet(integer: 0), to: 3)
        #expect(viewModel.groupChoices.map(\.name) == ["Eats", "Everyday", "Fun", "Later"])

        // Deleting a group keeps its tags; they become ungrouped.
        viewModel.deleteGroup("food")
        #expect(store.group("food") == nil)
        #expect(store.category("dining")?.groupID == nil)
        #expect(store.category("coffee") != nil)
        #expect(viewModel.sections.last?.title == "Ungrouped")
        #expect(viewModel.sections.last?.rows.map(\.name).contains("Dining") == true)
    }

    @Test func tagsAreCreatedEditedAndDeletedThroughDrafts() {
        let (viewModel, store, appState) = makeViewModel()
        var draft = viewModel.draft(for: .new(groupID: "everyday"))
        #expect(draft.groupID == "everyday")
        #expect(!draft.isValid)
        draft.name = "  Travel "
        draft.emoji = "✈️✈️"
        draft.color = .teal
        #expect(draft.isValid)
        #expect(draft.normalizedEmoji == "✈️")
        #expect(viewModel.save(draft, as: .new(groupID: "everyday")))
        let travel = store.categories.first { $0.name == "Travel" }
        #expect(travel?.emoji == "✈️")
        #expect(travel?.color == .teal)
        #expect(travel?.groupID == "everyday")

        var edit = viewModel.draft(for: .edit("gifts"))
        edit.name = "Presents"
        edit.groupID = "food"
        #expect(viewModel.save(edit, as: .edit("gifts")))
        #expect(store.category("gifts")?.name == "Presents")
        #expect(store.category("gifts")?.groupID == "food")

        #expect(TagDraft(name: "x", emoji: "  ").normalizedEmoji == Category.uncategorizedEmoji)

        appState.selectedTagID = "gifts"
        viewModel.deleteTag("gifts")
        #expect(store.category("gifts") == nil)
        #expect(appState.selectedTagID == nil)
    }

    @Test func deletingATagRemovesItFromEveryTransactionAfterAConfirmation() {
        let (viewModel, store, _) = makeViewModel()
        #expect(viewModel.usageCount(of: "dining") == 2)
        #expect(viewModel.deleteConfirmation(for: "dining") == "Delete Dining? It will be removed from 2 transactions.")
        #expect(viewModel.deleteConfirmation(for: "gifts").contains("2 transactions"))      // t3 and the income row

        viewModel.deleteTag("dining")
        #expect(store.transactions.first { $0.simplefinId == "t1" }?.tagIDs == ["coffee"])
        #expect(store.transactions.first { $0.simplefinId == "t2" }?.tagIDs == ["transport"])
        #expect(store.categories.map(\.id.rawValue) == ["coffee", "transport", "gifts"])
    }

    @Test func deletingTheOnlyTagOfAManualRowUnlocksIt() {
        let store = TagFixture.store([TagFixture.tx("solo", 5, tags: ["gifts"])])
        store.deleteTag("gifts")
        let row = store.transactions[0]
        #expect(row.tags.isEmpty)
        #expect(row.tagSource == nil)                            // not a locked "No tags": automation may tag it again
    }

    @Test func tagDetailListsEveryTransactionWithTheTag() {
        let (viewModel, _, _) = makeViewModel()
        let detail = viewModel.detail(for: "dining")
        #expect(detail?.transactionCount == 2)
        #expect(detail?.spent == 30)
    }

    @Test func noTagsIncludesAllHistoryAndTypesWithoutARecentLimit() {
        var transactions = (0..<60).map { TagFixture.tx("old-\($0)", 2) }
        for index in transactions.indices {
            transactions[index].postedDate = TagFixture.calendar.date(byAdding: .month, value: -2, to: TagFixture.posted)!
        }
        var pending = TagFixture.tx("pending", 3)
        pending.isPending = true
        var cleared = TagFixture.tx("cleared", 4)
        cleared.setManualTags([])
        transactions += [
            pending, cleared, TagFixture.tx("income", -100, kind: .income),
            TagFixture.tx("transfer", 20, kind: .transfer), TagFixture.tx("tagged", 5, tags: ["dining"])
        ]
        let (viewModel, _, appState) = makeViewModel(transactions)
        appState.transactionFilter = .pending
        let rows = viewModel.untaggedSections.flatMap(\.rows)
        #expect(Set(rows.map(\.id)) == Set(transactions.filter { $0.tags.isEmpty }.map(\.id)))
        #expect(rows.count == 64)
        #expect(rows.allSatisfy { $0.tags.isEmpty })
    }

    @Test func noTagsListUpdatesWhenTagsAreAssignedAndCleared() {
        let transaction = TagFixture.tx("untagged", 7)
        let (viewModel, store, _) = makeViewModel([transaction])
        #expect(viewModel.untaggedSections.flatMap(\.rows).map(\.id) == [transaction.id])
        store.setTags(["dining", "coffee"], for: transaction.id)
        #expect(viewModel.untaggedSections.isEmpty)
        #expect(viewModel.untaggedRow == nil)
        store.setTags([], for: transaction.id)
        #expect(viewModel.untaggedSections.flatMap(\.rows).map(\.id) == [transaction.id])
        #expect(viewModel.untaggedRow?.amount == 7)
    }

    @Test func noTagsRemainsAccessibleWithoutMonthlySpendingOrAnyCreatedTags() {
        let store = FinanceStore(snapshot: MockData.Snapshot(
            categories: [], groups: [], accounts: [TagFixture.account],
            transactions: [TagFixture.tx("transfer", 20, kind: .transfer)], netWorthHistory: []
        ))
        let state = AppState()
        let viewModel = TagsViewModel(store: store, appState: state)
        #expect(!viewModel.isEmpty)
        #expect(viewModel.untaggedRow?.amount == 0)
        #expect(viewModel.untaggedSections.flatMap(\.rows).count == 1)
    }

    @Test func noTagsDetailAndTransactionPreserveTheOpeningPage() {
        let (viewModel, _, state) = makeViewModel()
        state.select(.tags)
        viewModel.openUntaggedTransactions()
        viewModel.openUntaggedTransactions()
        #expect(state.navigationPath == [.untaggedTransactions])
        state.openTransaction(TagFixture.spending[3].id)
        #expect(state.destination == .tags)
        #expect(state.navigationPath == [.untaggedTransactions])
        state.selectedTransactionID = nil
        state.navigationPath.removeLast()
        #expect(state.destination == .tags)
    }
}

@MainActor
@Suite("Tag picker and the store's tag sets")
struct TagPickerTests {
    private func picker(_ selection: [CategoryID] = []) -> TagPickerModel {
        TagPickerModel(selection: selection, categories: TagFixture.categories)
    }

    @Test func selectionIsAnOrderedSetThatTogglesAndClears() {
        var model = picker(["coffee", "missing", "coffee"])
        #expect(model.selection == ["coffee"])                   // unknown and duplicate ids are dropped
        model.toggle("dining")

        #expect(model.selection == ["coffee", "dining"])
        model.toggle("coffee")
        #expect(model.selection == ["dining"])
        model.clear()
        #expect(model.selection.isEmpty)
    }

    @Test func rowsAreFlatAlphabeticalAndKeepSelectionWithoutReordering() {
        var model = picker(["dining"])
        let rows = model.rows(categories: TagFixture.categories)
        #expect(rows.map(\.pill.name) == ["Coffee", "Dining", "Gifts", "Transport"])
        #expect(rows.filter(\.isSelected).map(\.tagID) == ["dining"])
        model.toggle("coffee")
        #expect(model.rows(categories: TagFixture.categories).map(\.id) == rows.map(\.id))
        #expect(model.selection == ["dining", "coffee"])
    }

    @Test func applyingASetLocksOnlyTheSelectedTransaction() {
        let transactions = [
            TagFixture.tx("a", 5, merchant: "Blue Bottle", description: "BLUE BOTTLE COFFEE #1"),
            TagFixture.tx("b", 6, merchant: "Blue Bottle", description: "BLUE BOTTLE COFFEE #2"),
            TagFixture.tx("c", 7, tags: ["gifts"], merchant: "Blue Bottle", description: "BLUE BOTTLE COFFEE #3"),
            TagFixture.tx("d", 8, tags: ["transport"], source: .suggestion, merchant: "Blue Bottle", description: "BLUE BOTTLE COFFEE #4"),
        ]
        let store = TagFixture.store(transactions)
        let viewModel = TransactionsViewModel(store: store, appState: AppState())
        let id = store.transactions.first { $0.simplefinId == "a" }?.id ?? "?"
        viewModel.setTags(["dining", "coffee"], for: id)

        func row(_ key: String) -> Transaction? { store.transactions.first { $0.simplefinId == key } }
        #expect(row("a")?.tags == [TaggedAssignment(tagID: "dining", source: .manual), TaggedAssignment(tagID: "coffee", source: .manual)])
        #expect(row("a")?.tagsAreUserSet == true)
        #expect(row("b")?.tags.isEmpty == true)
        #expect(row("c")?.tagIDs == ["gifts"])                     // a rule/provider/manual tag is never replaced
        #expect(row("d")?.tags == [TaggedAssignment(tagID: "transport", source: .suggestion)])
    }

    @Test func choosingNoTagsLocksTheRowAndTouchesNoSiblings() {
        let transactions = [
            TagFixture.tx("a", 5, tags: ["dining"], source: .manual, merchant: "Cafe", description: "CAFE ONE"),
            TagFixture.tx("b", 5, tags: ["coffee"], source: .memory, merchant: "Cafe", description: "CAFE TWO"),
        ]
        let store = TagFixture.store(transactions)
        let id = store.transactions[0].id
        store.setTags([], for: id)
        #expect(store.transactions[0].tags.isEmpty)
        #expect(store.transactions[0].tagSource == .manual)       // locked "No tags"
        #expect(store.transactions[1].tagIDs == ["coffee"])
    }

    @Test func confirmingSuggestedTagsMakesAllOfThemManual() {
        let store = TagFixture.store([TagFixture.tx("a", 5, tags: ["dining", "coffee"], source: .suggestion)])
        let id = store.transactions[0].id
        #expect(store.transactions[0].isSuggested)
        store.setTags(store.transactions[0].tagIDs, for: id)
        #expect(store.transactions[0].tags.map(\.source) == [.manual, .manual])
        #expect(!store.transactions[0].isSuggested)
        #expect(store.transactions[0].tagIDs == ["dining", "coffee"])
    }

    @Test func searchMatchesAnyTagNameNotJustTheFirst() {
        let store = TagFixture.store(TagFixture.spending)
        let search = SearchViewModel(store: store, appState: AppState(), now: { TagFixture.now }, calendar: TagFixture.calendar)
        let rows = search.transactionSections(matching: "coffee").flatMap(\.rows)
        #expect(rows.map(\.merchant) == ["Merchant t1"])
    }
}

@MainActor
@Suite("Tag rows")
struct TagRowTests {
    private let lookup = Dictionary(uniqueKeysWithValues: TagFixture.categories.map { ($0.id, $0) })

    @Test func rowsCarryOnlyAssignedTags() {
        let two = TransactionRowModel(TagFixture.tx("a", 5, tags: ["dining", "coffee"]), categories: lookup, accountName: nil)
        #expect(two.tags.map(\.name) == ["Dining", "Coffee"])
        #expect(two.tag.name == "Dining")
        let none = TransactionRowModel(TagFixture.tx("b", 5), categories: lookup, accountName: nil)
        #expect(none.tags.isEmpty)
        let transfer = TransactionRowModel(TagFixture.tx("c", 5, tags: ["dining"], kind: .transfer), categories: lookup, accountName: nil)
        #expect(transfer.tags.map(\.name) == ["Dining"])
        #expect(transfer.amountKind == .transfer)
        let untaggedTransfer = TransactionRowModel(TagFixture.tx("untagged", 5, kind: .transfer), categories: lookup, accountName: nil)
        #expect(untaggedTransfer.tags.isEmpty)
        let suggested = TransactionRowModel(TagFixture.tx("d", 5, tags: ["dining", "coffee"], source: .suggestion), categories: lookup, accountName: nil)
        #expect(suggested.tags == two.tags)
    }

    @Test func upToTwoPillsThenAPlusNThatCollapsesBeforeAnythingWraps() {
        let pills = ["a", "b", "c", "d"].map { TagPillModel(emoji: "🏷️", name: $0, color: .gray) }

        let full = TagPillLayout(pills, density: .full)
        #expect(full.visible.map(\.name) == ["a", "b"])
        #expect(full.overflowCount == 2)                          // "+2"

        let compact = TagPillLayout(pills, density: .compact)
        #expect(compact.visible.map(\.name) == ["a"])
        #expect(compact.overflowCount == 3)

        let countOnly = TagPillLayout(pills, density: .countOnly)
        #expect(countOnly.visible.isEmpty)
        #expect(countOnly.overflowCount == 4)
        #expect(countOnly.hidden.map(\.name) == ["a", "b", "c", "d"])   // listed in the accessibility label
    }

    @Test func oneOrTwoTagsNeedNoPlusNAndASingleTagIsNeverHidden() {
        let one = [TagPillModel(emoji: "🏷️", name: "a", color: .gray)]
        let two = one + [TagPillModel(emoji: "🏷️", name: "b", color: .gray)]
        for density in TagPillLayout.Density.allCases {
            #expect(TagPillLayout(one, density: density).visible.count == 1)
            #expect(TagPillLayout(one, density: density).overflowCount == 0)
        }
        #expect(TagPillLayout(two, density: .full).overflowCount == 0)
        #expect(TagPillLayout(two, density: .compact).overflowCount == 1)
    }
}

@MainActor
@Suite("Demo data")
struct TagDemoDataTests {
    @Test func demoHasGroupsAndMultiTagTransactions() {
        let snapshot = MockData.snapshot()
        #expect(snapshot.groups.map(\.name) == ["Food & drink", "Everyday", "Home & bills"])
        let groupIDs = Set(snapshot.groups.map(\.id))
        #expect(snapshot.categories.contains { $0.groupID != nil })
        #expect(snapshot.categories.compactMap(\.groupID).allSatisfy { groupIDs.contains($0) })
        #expect(snapshot.categories.contains { $0.groupID == nil })                  // Income, Other: ungrouped
        #expect(snapshot.transactions.contains { $0.tags.count >= 2 })
        let known = Set(snapshot.categories.map(\.id))
        #expect(snapshot.transactions.allSatisfy { Set($0.tagIDs).isSubset(of: known) })
    }

    @Test func demoHasASuggestedMultiTagSetLikeDiningPlusCoffee() {
        let snapshot = MockData.snapshot()
        let suggested = snapshot.transactions.first { $0.isSuggested && $0.tags.count >= 2 }
        #expect(suggested?.tagIDs == [MockData.categoryID("dining"), MockData.categoryID("coffee")])
    }

    @Test func liveStoresSeedOnlyTheEightUngroupedDefaults() {
        let defaults = MockData.defaultCategories
        #expect(defaults.count == 8)
        #expect(defaults.allSatisfy { $0.groupID == nil })
    }

    @Test func theDemoTagsScreenShowsRealGroupsAndAnHonestTotal() {
        let store = FinanceStore(snapshot: MockData.snapshot())
        let viewModel = TagsViewModel(store: store, appState: AppState())
        #expect(viewModel.sections.map(\.title).prefix(3) == ["Food & drink", "Everyday", "Home & bills"])
        #expect(viewModel.hasGroups)
    }
}
