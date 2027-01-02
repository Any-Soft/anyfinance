import Foundation

/// Shared by Dashboard and Transactions. Conditions combine with AND; selections within
/// tags, groups or accounts combine with OR. Amounts compare magnitudes, without currency conversion.
struct TransactionFilter: Hashable, Codable, Sendable {
    enum Status: String, CaseIterable, Identifiable, Codable, Sendable {
        case all, pending, posted
        var id: Self { self }
        var title: String { rawValue.capitalized }
    }

    var name = ""
    var minimumAmount: Decimal?
    var maximumAmount: Decimal?
    var tagIDs: Set<CategoryID> = []
    var groupIDs: Set<TagGroupID> = []
    var accountIDs: Set<AccountID> = []
    var includesUntagged = false
    var includesUngrouped = false
    var status: Status = .all
    var kind: TransactionKind?
    var startDate: Date?
    var endDate: Date?

    static let all = TransactionFilter()
    static let pending = TransactionFilter(status: .pending)

    var activeCount: Int {
        [!name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
         minimumAmount != nil || maximumAmount != nil,
         !tagIDs.isEmpty || includesUntagged, !groupIDs.isEmpty || includesUngrouped,
         !accountIDs.isEmpty, status != .all, kind != nil,
         startDate != nil || endDate != nil].filter { $0 }.count
    }

    var isActive: Bool { activeCount > 0 }
    func hasValidBounds(calendar: Calendar = .current) -> Bool {
        if let minimumAmount, minimumAmount < 0 { return false }
        if let maximumAmount, maximumAmount < 0 { return false }
        if let minimumAmount, let maximumAmount, minimumAmount > maximumAmount { return false }
        if let startDate, let endDate, calendar.startOfDay(for: startDate) > calendar.startOfDay(for: endDate) { return false }
        return true
    }
    var title: String {
        if self == .pending { return "Pending" }
        return activeCount == 1 ? "1 filter" : "\(activeCount) filters"
    }

    func matches(_ transaction: Transaction, categories: [CategoryID: Category] = [:], calendar: Calendar = .current) -> Bool {
        let query = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty,
           !transaction.merchant.localizedStandardContains(query),
           !transaction.originalDescription.localizedStandardContains(query) { return false }
        let amount = transaction.amount.magnitude
        if let minimumAmount, amount < minimumAmount { return false }
        if let maximumAmount, amount > maximumAmount { return false }
        if status == .pending, !transaction.isPending { return false }
        if status == .posted, transaction.isPending { return false }
        if let kind, transaction.kind != kind { return false }
        if !accountIDs.isEmpty, !accountIDs.contains(transaction.accountID) { return false }

        if !tagIDs.isEmpty || includesUntagged {
            let matchesTag = transaction.tagIDs.contains(where: tagIDs.contains)
            if !matchesTag && !(includesUntagged && transaction.tagIDs.isEmpty) { return false }
        }
        if !groupIDs.isEmpty || includesUngrouped {
            let matchesGroup = transaction.tagIDs.contains { id in
                if let groupID = categories[id]?.groupID { return groupIDs.contains(groupID) }
                return includesUngrouped
            }
            if !matchesGroup { return false }
        }
        if let startDate, transaction.postedDate < calendar.startOfDay(for: startDate) { return false }
        if let endDate {
            let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDate)) ?? endDate
            if transaction.postedDate >= end { return false }
        }
        return true
    }
}
