import Foundation
import Observation

/// The "Add to Splitwise" form for one transaction: prefilled from the transaction, validated here (never in the
/// view), submitted through `SplitwiseController`. All money is integer cents (`SplitwiseSplit.swift`).
///
/// Nothing in here can block the rest of the app: a failure becomes `errorMessage` and the sheet stays open.
@MainActor
@Observable
final class SplitwiseSheetModel: Identifiable {
    enum Audience: String, CaseIterable, Identifiable, Sendable {
        case friends
        case group

        var id: String { rawValue }
        var title: String { self == .friends ? "Friends" : "Group" }
    }

    enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    /// One participant's line in the split list.
    struct ShareRow: Identifiable, Hashable, Sendable {
        let id: Int
        let name: String
        let isMe: Bool
        /// Their owed amount, formatted, when the split is valid; nil otherwise.
        let owedText: String?
    }

    /// Splitwise's categories, one parent heading with its subcategories (only subcategories can be picked).
    struct CategorySection: Identifiable, Hashable, Sendable {
        let id: Int
        let title: String
        let items: [SplitwiseSubcategory]
    }

    // MARK: Prefilled (editable)

    let transactionID: TransactionID
    let currencyCode: String
    let date: Date
    var descriptionText: String
    var costText: String
    var note = ""
    var query = ""
    var categoryID: Int?

    // MARK: Choices

    private(set) var audience: Audience = .friends
    private(set) var selectedGroupID: Int?
    private(set) var selectedFriendIDs: Set<Int> = []
    private(set) var method: SplitwiseSplitMethod = .equal
    private(set) var exactText: [Int: String] = [:]
    private(set) var percentText: [Int: String] = [:]
    private var chosenPayerID: Int?

    // MARK: Loaded / state

    private(set) var loadState: LoadState = .loading
    private(set) var isSubmitting = false
    private(set) var didCreate = false
    private(set) var errorMessage: String?
    /// Set when a load or create failed with a refused key (401) or a restricted plan (403): the sheet then offers to
    /// add it by hand instead. Other failures (network, rate limit, validation) keep their normal message only.
    private(set) var fallbackReason: SplitwiseAddMode.Reason?
    private(set) var me: SplitwiseProfile?
    private(set) var groups: [SplitwiseGroup] = []
    private(set) var friends: [SplitwisePerson] = []
    private(set) var categories: [SplitwiseCategory] = []

    @ObservationIgnored private let controller: SplitwiseController
    /// Expenses already made from AnyFinance, as they were when the sheet opened: the source of "Recent".
    @ObservationIgnored private let recentLinks: [SplitwiseLink]
    @ObservationIgnored private let onCreated: @MainActor (SplitwiseLink) -> Void
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let locale: Locale
    @ObservationIgnored private let calendar: Calendar

    init(
        transactionID: TransactionID, merchant: String, amount: Decimal, currencyCode: String, date: Date,
        controller: SplitwiseController, recentLinks: [SplitwiseLink] = [],
        onCreated: @escaping @MainActor (SplitwiseLink) -> Void,
        now: @escaping () -> Date = { Date() }, locale: Locale = .current, calendar: Calendar = .current
    ) {
        self.transactionID = transactionID
        self.currencyCode = currencyCode
        self.date = date
        self.descriptionText = merchant
        // Outflows are the usual case: the absolute value, to cents.
        self.costText = SplitwiseMoney.string(cents: SplitwiseMoney.cents(fromAmount: amount))
        self.controller = controller
        self.recentLinks = recentLinks
        self.onCreated = onCreated
        self.now = now
        self.locale = locale
        self.calendar = calendar
    }

    /// The expense date as shown in the sheet ("Dec 5, 2026"), in the model's own locale, calendar and time zone.
    var dateText: String {
        date.formatted(Date.FormatStyle(
            date: .abbreviated, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone
        ))
    }

    private static func fallback(for error: Error) -> SplitwiseAddMode.Reason? {
        (error as? SplitwiseError).flatMap { SplitwiseAddMode.fallbackReason(for: $0) }
    }

    // MARK: Loading

    func load() async {
        if loadState == .loaded { return }
        loadState = .loading
        fallbackReason = nil
        do {
            let data = try await controller.loadPickerData()
            me = data.me
            groups = data.groups
            friends = data.friends
            categories = data.categories
            if categoryID == nil { categoryID = SplitwiseCategory.defaultSubcategoryID(in: data.categories) }
            loadState = .loaded
        } catch {
            fallbackReason = Self.fallback(for: error)
            loadState = .failed(controller.describe(error))
        }
    }

    // MARK: Derived: cost and people

    var totalCents: Int? {
        guard let cents = SplitwiseMoney.parseHundredths(costText), cents > 0 else { return nil }
        return cents
    }

    var selectedGroup: SplitwiseGroup? { groups.first { $0.id == selectedGroupID } }

    /// Friends matching the search text: the people most recently split with first, then everyone else by name.
    var friendSections: SplitwiseRecents.Sections<SplitwisePerson> {
        SplitwiseRecents.sections(
            friends.filter { $0.id != me?.id }, id: \.id, name: \.displayName,
            lastUsed: SplitwiseRecents.lastFriendSplits(in: recentLinks, excluding: me?.id), query: query
        )
    }

    /// Groups matching the search text: the groups most recently added to first, then the rest by name.
    var groupSections: SplitwiseRecents.Sections<SplitwiseGroup> {
        SplitwiseRecents.sections(
            groups, id: \.id, name: \.name, lastUsed: SplitwiseRecents.lastGroupSplits(in: recentLinks), query: query
        )
    }

    var visibleGroups: [SplitwiseGroup] { groupSections.all }
    var visibleFriends: [SplitwisePerson] { friendSections.all }

    /// Everyone in the expense: me first, then the group's other members or the picked friends, by name.
    var participants: [SplitwisePerson] {
        guard let me else { return [] }
        let myself = SplitwisePerson(id: me.id, firstName: me.displayName, lastName: nil)
        let others: [SplitwisePerson]
        switch audience {
        case .group:
            others = (selectedGroup?.members ?? []).filter { $0.id != me.id }
        case .friends:
            others = friends.filter { selectedFriendIDs.contains($0.id) && $0.id != me.id }
        }
        return [myself] + others.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    var participantIDs: [Int] { participants.map(\.id) }

    /// Who paid: the pick when it is still in the split, else me.
    var payerID: Int? {
        guard let me else { return nil }
        if let chosenPayerID, participantIDs.contains(chosenPayerID) { return chosenPayerID }
        return me.id
    }

    var payerIsMe: Bool { payerID == me?.id }

    // MARK: Intents

    func setAudience(_ value: Audience) {
        guard value != audience else { return }
        audience = value
        participantsChanged()
    }

    func selectGroup(_ id: Int?) {
        selectedGroupID = id
        participantsChanged()
    }

    func toggleFriend(_ id: Int) {
        if selectedFriendIDs.contains(id) { selectedFriendIDs.remove(id) } else { selectedFriendIDs.insert(id) }
        participantsChanged()
    }

    func setPayer(_ id: Int) { chosenPayerID = id }

    func setMethod(_ value: SplitwiseSplitMethod) {
        method = value
        seedTypedValuesIfNeeded()
    }

    func exactAmount(for id: Int) -> String { exactText[id] ?? "" }
    func setExactAmount(_ text: String, for id: Int) { exactText[id] = text }
    func percent(for id: Int) -> String { percentText[id] ?? "" }
    func setPercent(_ text: String, for id: Int) { percentText[id] = text }

    /// Typed amounts belong to a set of people; when it changes, start the typed columns over from an equal split.
    private func participantsChanged() {
        exactText = [:]
        percentText = [:]
        seedTypedValuesIfNeeded()
    }

    /// Switching to Amounts or Percent starts from the equal split (editable), not from blanks.
    private func seedTypedValuesIfNeeded() {
        guard let payer = payerID, let total = totalCents else { return }
        let ids = participantIDs
        guard ids.count >= 2 else { return }
        switch method {
        case .equal:
            break
        case .exact where exactText.isEmpty:
            let owed = SplitwiseSplitCalculator.equalOwed(totalCents: total, participantIDs: ids, payerID: payer)
            exactText = owed.mapValues { SplitwiseMoney.string(cents: $0) }
        case .percent where percentText.isEmpty:
            let owed = SplitwiseSplitCalculator.equalOwed(totalCents: 10_000, participantIDs: ids, payerID: payer)
            percentText = owed.mapValues { SplitwiseMoney.string(cents: $0) }
        default:
            break
        }
    }

    // MARK: Validation

    /// The shares, or the first reason they can't be sent.
    var splitResult: Result<[SplitwiseShare], SplitwiseSplitIssue> {
        guard let total = totalCents, let payer = payerID else { return .failure(.invalidTotal) }
        return SplitwiseSplitCalculator.shares(for: SplitwiseSplitInput(
            totalCents: total, participantIDs: participantIDs, payerID: payer, method: method,
            exactText: exactText, percentText: percentText
        ))
    }

    func format(cents: Int) -> String {
        AmountFormat.string(Decimal(cents) / 100, kind: .balance, currencyCode: currencyCode, locale: locale)
    }

    private var trimmedDescription: String { descriptionText.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Why Add is disabled; nil when the form can be sent.
    var validationMessage: String? {
        if loadState != .loaded { return nil }
        if trimmedDescription.isEmpty { return "Enter a description." }
        if case .failure(let issue) = splitResult { return issue.message(format: { self.format(cents: $0) }) }
        return nil
    }

    var canSubmit: Bool {
        loadState == .loaded && !isSubmitting && !didCreate && validationMessage == nil
    }

    /// One line per participant with their owed amount (nil while the split is invalid).
    var shareRows: [ShareRow] {
        var owed: [Int: Int] = [:]
        if case .success(let shares) = splitResult { owed = Dictionary(uniqueKeysWithValues: shares.map { ($0.userID, $0.owedCents) }) }
        return participants.map { person in
            let isMe = person.id == me?.id
            return ShareRow(
                id: person.id, name: isMe ? "You" : person.displayName, isMe: isMe,
                owedText: owed[person.id].map { format(cents: $0) }
            )
        }
    }

    /// "Equal group shape" is only used where Splitwise's docs allow it (real group, equal, I paid).
    var usesEqualGroupShape: Bool {
        guard let me, let payerID else { return false }
        if case .equalGroup = SplitwiseCreateExpenseRequest.shape(
            groupID: audience == .group ? selectedGroupID : nil, method: method, payerID: payerID, meID: me.id, shares: []
        ) { return true }
        return false
    }

    /// Whole-subcategory list for the monochrome category picker, parent headings only as section titles.
    var categorySections: [CategorySection] {
        categories.filter { !$0.subcategories.isEmpty }.map { CategorySection(id: $0.id, title: $0.name, items: $0.subcategories) }
    }

    var categoryName: String? {
        categories.flatMap(\.subcategories).first { $0.id == categoryID }?.name
    }

    // MARK: Request

    /// The request for the current form, nil while it isn't valid.
    func makeRequest() -> SplitwiseCreateExpenseRequest? {
        guard let me, let payerID, let total = totalCents, trimmedDescription.isEmpty == false,
              case .success(let shares) = splitResult else { return nil }
        let groupID = audience == .group ? selectedGroupID : nil
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return SplitwiseCreateExpenseRequest(
            costCents: total, description: trimmedDescription, details: trimmedNote.isEmpty ? nil : trimmedNote,
            date: date, currencyCode: currencyCode, categoryID: categoryID,
            shape: SplitwiseCreateExpenseRequest.shape(
                groupID: groupID, method: method, payerID: payerID, meID: me.id, shares: shares
            ),
            calendar: calendar
        )
    }

    // MARK: Submit

    /// Creates the expense. True only when Splitwise really made it (200 AND empty `errors`). On failure the sheet
    /// stays open with a message; a second tap can't double-submit while one is in flight or after one succeeded.
    func submit() async -> Bool {
        guard canSubmit, let me, let request = makeRequest() else { return false }
        isSubmitting = true
        errorMessage = nil
        fallbackReason = nil
        defer { isSubmitting = false }
        do {
            let created = try await controller.createExpense(request)
            var localShare: Int?
            if case .success(let shares) = splitResult { localShare = shares.first { $0.userID == me.id }?.owedCents }
            let link = SplitwiseLink(
                transactionID: transactionID, expenseID: created.id,
                groupID: audience == .group ? selectedGroupID : nil,
                friendIDs: audience == .friends ? selectedFriendIDs.sorted() : [],
                myOwedCents: created.owedCents(for: me.id) ?? localShare ?? 0,
                currencyCode: created.currencyCode ?? currencyCode, createdAt: now()
            )
            didCreate = true
            onCreated(link)
            return true
        } catch {
            fallbackReason = Self.fallback(for: error)
            errorMessage = controller.describe(error)
            return false
        }
    }
}
