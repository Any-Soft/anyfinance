import Foundation

/// One day of transaction rows under a caps header.
struct TransactionSection: Identifiable, Hashable, Sendable {
    let day: Date
    let title: String
    let rows: [TransactionRowModel]

    var id: Date { day }
}

/// Groups transactions by day (newest first) into captioned sections of ready-to-render rows. Shared by the
/// Dashboard recent activity section, the Transactions list, search results, and account / tag detail.
struct TransactionSectioner: Sendable {
    var titles: DateSectionTitle

    init(titles: DateSectionTitle = DateSectionTitle()) {
        self.titles = titles
    }

    /// - Parameters:
    ///   - showsAccount: pass false on screens that already say which account it is.
    ///   - limit: caps the number of ROWS (not sections), keeping the newest.
    ///   - splitwiseLinked: transactions already in Splitwise (their rows show the marker).
    func sections(
        from transactions: [Transaction],
        categories: [CategoryID: Category],
        accountNames: [AccountID: String],
        showsAccount: Bool = true,
        limit: Int? = nil,
        splitwiseLinked: Set<TransactionID> = []
    ) -> [TransactionSection] {
        let sorted = transactions.sorted { $0.postedDate > $1.postedDate }
        let kept = limit.map { Array(sorted.prefix($0)) } ?? sorted
        return TransactionDay.group(kept, calendar: titles.calendar).map { day in
            TransactionSection(
                day: day.day,
                title: titles.title(for: day.day),
                rows: day.transactions.map { transaction in
                    TransactionRowModel(
                        transaction,
                        categories: categories,
                        accountName: showsAccount ? accountNames[transaction.accountID] : nil,
                        isInSplitwise: splitwiseLinked.contains(transaction.id)
                    )
                }
            )
        }
    }
}
