import Foundation

/// Realistic mock data: 7 accounts (one of them a credit card seeded as "Other", to show account settings), 10 tags in
/// 3 groups (the 8 defaults, one per tag hue, plus two demo-only extras), about 60 transactions over
/// two months (so "this month vs last month" has something to compare), and a year of net-worth history.
/// Demo mode and every SwiftUI preview use this same data. All institutions are fictional (`.example` domains).
/// Dates are relative to `now`, so the list always looks current.
enum MockData {
    struct Snapshot: Sendable {
        let categories: [Category]
        let groups: [TagGroup]
        let accounts: [Account]
        let transactions: [Transaction]
        let netWorthHistory: [BalancePoint]
        /// Demo: one dinner is already in Splitwise, so the marker is easy to find.
        var splitwiseLinks: [SplitwiseLink] = []
    }

    static func snapshot(now: Date = .now, calendar: Calendar = .current,
                         includesOlderTransaction: Bool = false) -> Snapshot {
        let categories = makeDemoCategories()
        let accounts = makeAccounts(now: now)
        var transactions = makeTransactions(now: now, calendar: calendar)
        if includesOlderTransaction { transactions.append(makeOlderTransaction(now: now, calendar: calendar)) }
        let netWorth = accounts.reduce(Decimal.zero) { $0 + $1.balance }
        return Snapshot(
            categories: categories,
            groups: makeGroups(),
            accounts: accounts,
            transactions: transactions,
            netWorthHistory: makeHistory(netWorth: netWorth, now: now, calendar: calendar),
            splitwiseLinks: makeSplitwiseLinks(transactions: transactions, now: now)
        )
    }

    /// The newest "Din Tai Fung" dinner, split with one friend (through the API): half of $68.30, with the odd cent going to the payer (me).
    private static func makeSplitwiseLinks(transactions: [Transaction], now: Date) -> [SplitwiseLink] {
        guard let dinner = transactions.first(where: { $0.merchant == "Din Tai Fung" && $0.amount == cents(-6830) }) else {
            return []
        }
        var links = [SplitwiseLink(
            transactionID: dinner.id, expenseID: 4_200_001, groupID: nil, friendIDs: [2],
            myOwedCents: 3415, currencyCode: dinner.currencyCode, createdAt: dinner.postedDate
        )]
        // Also one marked by hand (copy & open, no API), so both marker kinds show in demo mode.
        if let lunch = transactions.first(where: { $0.merchant == "Sweetgreen" }) {
            links.append(.manual(transactionID: lunch.id, currencyCode: lunch.currencyCode, createdAt: lunch.postedDate))
        }
        return links
    }

    // MARK: Helpers

    /// Exact decimal from integer cents (avoids binary-float literal error).
    private static func cents(_ value: Int) -> Decimal { Decimal(value) / 100 }

    static func accountID(_ key: String) -> AccountID { AccountID("ACT-mock-\(key)") }
    static func categoryID(_ key: String) -> CategoryID { CategoryID("CAT-mock-\(key)") }
    static func groupID(_ key: String) -> TagGroupID { TagGroupID("GRP-mock-\(key)") }

    // MARK: Categories (all eight tag hues; emoji come from `CategoryEmoji` by name)

    /// The default tags seeded into SwiftData once (tags are local, not from SimpleFIN). Ungrouped: a real store never
    /// puts the user's tags into groups they did not choose.
    static var defaultCategories: [Category] { makeCategories() }

    /// Demo and previews: the defaults sorted into groups, plus two extra tags so multi-tag rows have something to show.
    private static func makeDemoCategories() -> [Category] {
        let grouping: [String: String] = [
            "groceries": "food", "dining": "food", "coffee": "food", "datenight": "food",
            "transport": "everyday", "shopping": "everyday",
            "utilities": "home", "subscriptions": "home",
        ]
        let extras = [
            Category(id: categoryID("coffee"), name: "Coffee", color: .gold, emoji: "☕️"),
            Category(id: categoryID("datenight"), name: "Date night", color: .purple, emoji: "🕯️"),
        ]
        return (makeCategories() + extras).map { category in
            var category = category
            category.groupID = grouping.first { categoryID($0.key) == category.id }.map { groupID($0.value) }
            return category
        }
    }

    /// Demo tag groups, in display order.
    static func makeGroups() -> [TagGroup] {
        [
            TagGroup(id: groupID("food"), name: "Food & drink", sortOrder: 0),
            TagGroup(id: groupID("everyday"), name: "Everyday", sortOrder: 1),
            TagGroup(id: groupID("home"), name: "Home & bills", sortOrder: 2),
        ]
    }

    private static func makeCategories() -> [Category] {
        [
            Category(id: categoryID("groceries"), name: "Groceries", color: .green),
            Category(id: categoryID("dining"), name: "Dining", color: .pink),
            Category(id: categoryID("transport"), name: "Transport", color: .orange),
            Category(id: categoryID("utilities"), name: "Utilities", color: .teal),
            Category(id: categoryID("shopping"), name: "Shopping", color: .gold),
            Category(id: categoryID("subscriptions"), name: "Subscriptions", color: .purple),
            Category(id: categoryID("income"), name: "Income", color: .blue),
            Category(id: categoryID("other"), name: "Other", color: .gray),
        ]
    }

    // MARK: Accounts

    private static func makeAccounts(now: Date) -> [Account] {
        let harbor = Institution(id: "ORG-harbor", name: "Harbor Bank", domain: "harborbank.example")
        let summit = Institution(id: "ORG-summit", name: "Summit Credit", domain: "summitcredit.example")
        let orchard = Institution(id: "ORG-orchard", name: "Orchard Card", domain: "orchardcard.example")
        let brightline = Institution(id: "ORG-brightline", name: "Brightline", domain: "brightline.example")
        let keystone = Institution(id: "ORG-keystone", name: "Keystone Lending", domain: "keystonelending.example")
        let meridian = Institution(id: "ORG-meridian", name: "Meridian Bank", domain: "meridianbank.example")

        func account(
            _ key: String, _ name: String, _ org: Institution, _ type: AccountType,
            balance: Int, available: Int? = nil, limit: Int? = nil, mask: String? = nil
        ) -> Account {
            Account(
                simplefinId: "ACT-mock-\(key)",
                name: name,
                institution: org,
                type: type,
                currencyCode: "USD",
                balance: cents(balance),
                availableBalance: available.map(cents),
                creditLimit: limit.map(cents),
                balanceDate: now,
                mask: mask
            )
        }

        return [
            account("checking", "Everyday Checking", harbor, .checking, balance: 421_862, available: 418_362, mask: "6717"),
            account("savings", "High-Yield Savings", harbor, .savings, balance: 1_845_000, available: 1_845_000, mask: "4471"),
            account("summit", "Summit Cash Card", summit, .creditCard, balance: -123_648, limit: 800_000, mask: "2210"),
            account("orchard", "Orchard Rewards Visa", orchard, .creditCard, balance: -41_219, limit: 500_000, mask: "9034"),
            account("brokerage", "Individual Brokerage", brightline, .investment, balance: 5_231_077),
            account("auto", "Auto Loan", keystone, .loan, balance: -1_182_040),
            // Obviously a card, but seeded as Other with a positive balance: Account settings > Type > Credit card
            // regroups it and turns it into a liability (-$420), so net worth drops.
            account("meridian", "Meridian Freedom Visa", meridian, .other, balance: 42_000, mask: "5521"),
        ]
    }

    // MARK: Transactions

    private struct Seed {
        let daysAgo: Int
        let hour: Int
        let merchant: String
        let description: String
        /// Signed cents. Negative = money out.
        let cents: Int
        let account: String
        let category: String?
        /// More tags after `category`, so demo rows show multi-tag pills.
        var also: [String] = []
        var kind: TransactionKind = .regular
        var pending = false
        /// An AI-assigned tag set for demo data without running the model.
        var suggested = false
    }

    private static let seeds: [Seed] = [
        Seed(daysAgo: 0, hour: 9, merchant: "Blue Bottle Coffee", description: "BLUE BOTTLE COFFEE #112 SF CA", cents: -675, account: "orchard", category: "dining", also: ["coffee"], pending: true, suggested: true),
        Seed(daysAgo: 0, hour: 8, merchant: "Whole Foods Market", description: "WHOLEFDS MKT 10432", cents: -8412, account: "summit", category: "groceries", pending: true),
        Seed(daysAgo: 1, hour: 19, merchant: "Uber", description: "UBER *TRIP HELP.UBER.COM", cents: -2340, account: "orchard", category: "transport", also: ["datenight"], suggested: true),
        Seed(daysAgo: 1, hour: 13, merchant: "Chipotle", description: "CHIPOTLE 2210", cents: -1485, account: "orchard", category: "dining"),
        Seed(daysAgo: 2, hour: 6, merchant: "Acme Payroll", description: "ACME INC DIRECT DEP PAYROLL", cents: 285_000, account: "checking", category: "income", kind: .income),
        Seed(daysAgo: 2, hour: 4, merchant: "Netflix", description: "NETFLIX.COM", cents: -1549, account: "summit", category: "subscriptions"),
        Seed(daysAgo: 3, hour: 18, merchant: "Trader Joe's", description: "TRADER JOE S #551", cents: -6137, account: "summit", category: "groceries"),
        Seed(daysAgo: 3, hour: 8, merchant: "Shell", description: "SHELL OIL 57444", cents: -4820, account: "summit", category: "transport"),
        Seed(daysAgo: 4, hour: 21, merchant: "Amazon", description: "AMZN MKTP US*2K4", cents: -12_999, account: "orchard", category: "shopping", suggested: true),
        Seed(daysAgo: 5, hour: 4, merchant: "Spotify", description: "SPOTIFY USA", cents: -1199, account: "summit", category: "subscriptions"),
        Seed(daysAgo: 5, hour: 12, merchant: "Sweetgreen", description: "SWEETGREEN SOMA", cents: -1725, account: "orchard", category: "dining"),
        Seed(daysAgo: 6, hour: 7, merchant: "Pacific Gas and Electric Company", description: "PGE WEB ONLINE", cents: -11_250, account: "checking", category: "utilities"),
        Seed(daysAgo: 6, hour: 10, merchant: "Transfer to Savings", description: "ONLINE TRANSFER TO SAV ...4471", cents: -50_000, account: "checking", category: nil, kind: .transfer),
        Seed(daysAgo: 6, hour: 10, merchant: "Transfer from Checking", description: "ONLINE TRANSFER FROM CHK ...2210", cents: 50_000, account: "savings", category: nil, kind: .transfer),
        Seed(daysAgo: 7, hour: 22, merchant: "Lyft", description: "LYFT *RIDE SUN 10PM", cents: -1860, account: "orchard", category: "transport"),
        Seed(daysAgo: 8, hour: 17, merchant: "Safeway", description: "SAFEWAY #1822", cents: -7308, account: "summit", category: "groceries"),
        Seed(daysAgo: 8, hour: 6, merchant: "Comcast", description: "COMCAST CABLE COMM", cents: -7999, account: "checking", category: "utilities"),
        Seed(daysAgo: 9, hour: 15, merchant: "Target", description: "TARGET 00018277", cents: -5642, account: "orchard", category: "shopping"),
        Seed(daysAgo: 10, hour: 5, merchant: "Interest Paid", description: "INTEREST PAYMENT", cents: 1284, account: "savings", category: "income", kind: .income),
        Seed(daysAgo: 10, hour: 20, merchant: "Din Tai Fung", description: "DIN TAI FUNG SC", cents: -6830, account: "orchard", category: "dining", also: ["datenight"]),
        Seed(daysAgo: 11, hour: 3, merchant: "Apple iCloud", description: "APPLE.COM/BILL", cents: -299, account: "summit", category: "subscriptions"),
        Seed(daysAgo: 12, hour: 8, merchant: "Chevron", description: "CHEVRON 0094821", cents: -5210, account: "summit", category: "transport"),
        Seed(daysAgo: 13, hour: 11, merchant: "Costco", description: "COSTCO WHSE #144", cents: -14_377, account: "summit", category: "groceries", also: ["shopping"]),
        Seed(daysAgo: 13, hour: 14, merchant: "Nike", description: "NIKE.COM", cents: -9600, account: "orchard", category: "shopping"),
        Seed(daysAgo: 14, hour: 16, merchant: "Venmo from Alex", description: "VENMO CASHOUT", cents: 4500, account: "checking", category: "income", kind: .income),
        Seed(daysAgo: 15, hour: 12, merchant: "Panera Bread", description: "PANERA BREAD #4417", cents: -1240, account: "orchard", category: "dining"),
        Seed(daysAgo: 16, hour: 7, merchant: "Water Utility", description: "CITY WATER UTIL", cents: -3820, account: "checking", category: "utilities"),
        Seed(daysAgo: 17, hour: 8, merchant: "Caltrain", description: "CALTRAIN CLIPPER", cents: -950, account: "orchard", category: "transport"),
        Seed(daysAgo: 18, hour: 9, merchant: "Auto Loan Payment", description: "KEYSTONE LENDING PMT", cents: -38_500, account: "checking", category: nil, kind: .transfer),
        Seed(daysAgo: 19, hour: 6, merchant: "Acme Payroll", description: "ACME INC DIRECT DEP PAYROLL", cents: 285_000, account: "checking", category: "income", kind: .income),
        Seed(daysAgo: 20, hour: 18, merchant: "SQ *MARKET 4421", description: "SQ *MARKET 4421 SAN FRANCISCO", cents: -2215, account: "orchard", category: nil),
        Seed(daysAgo: 21, hour: 12, merchant: "Chipotle", description: "CHIPOTLE 2210", cents: -1485, account: "orchard", category: "dining"),
        Seed(daysAgo: 22, hour: 18, merchant: "Whole Foods Market", description: "WHOLEFDS MKT 10432", cents: -9120, account: "summit", category: "groceries"),
        Seed(daysAgo: 23, hour: 8, merchant: "Shell", description: "SHELL OIL 57444", cents: -4510, account: "summit", category: "transport"),
        Seed(daysAgo: 24, hour: 4, merchant: "Netflix", description: "NETFLIX.COM", cents: -1549, account: "summit", category: "subscriptions"),
        Seed(daysAgo: 25, hour: 20, merchant: "Din Tai Fung", description: "DIN TAI FUNG SC", cents: -7420, account: "orchard", category: "dining", also: ["datenight"]),
        Seed(daysAgo: 26, hour: 15, merchant: "Target", description: "TARGET 00018277", cents: -8355, account: "orchard", category: "shopping"),
        Seed(daysAgo: 27, hour: 7, merchant: "PG&E", description: "PGE WEB ONLINE", cents: -9880, account: "checking", category: "utilities"),
        Seed(daysAgo: 28, hour: 6, merchant: "Acme Payroll", description: "ACME INC DIRECT DEP PAYROLL", cents: 285_000, account: "checking", category: "income", kind: .income),
        Seed(daysAgo: 29, hour: 17, merchant: "Safeway", description: "SAFEWAY #1822", cents: -6215, account: "summit", category: "groceries"),
        Seed(daysAgo: 30, hour: 9, merchant: "Uber", description: "UBER *TRIP HELP.UBER.COM", cents: -1890, account: "orchard", category: "transport"),
        Seed(daysAgo: 31, hour: 13, merchant: "Sweetgreen", description: "SWEETGREEN SOMA", cents: -1725, account: "orchard", category: "dining"),
        Seed(daysAgo: 33, hour: 4, merchant: "Spotify", description: "SPOTIFY USA", cents: -1199, account: "summit", category: "subscriptions"),
        Seed(daysAgo: 34, hour: 11, merchant: "Costco", description: "COSTCO WHSE #144", cents: -17_204, account: "summit", category: "groceries"),
        Seed(daysAgo: 35, hour: 14, merchant: "Nike", description: "NIKE.COM", cents: -7400, account: "orchard", category: "shopping"),
        Seed(daysAgo: 36, hour: 8, merchant: "Comcast", description: "COMCAST CABLE COMM", cents: -7999, account: "checking", category: "utilities"),
        Seed(daysAgo: 38, hour: 12, merchant: "Panera Bread", description: "PANERA BREAD #4417", cents: -1380, account: "orchard", category: "dining"),
        Seed(daysAgo: 40, hour: 18, merchant: "Trader Joe's", description: "TRADER JOE S #551", cents: -5841, account: "summit", category: "groceries"),
        Seed(daysAgo: 41, hour: 8, merchant: "Chevron", description: "CHEVRON 0094821", cents: -5320, account: "summit", category: "transport"),
        Seed(daysAgo: 43, hour: 6, merchant: "Acme Payroll", description: "ACME INC DIRECT DEP PAYROLL", cents: 285_000, account: "checking", category: "income", kind: .income),
        Seed(daysAgo: 44, hour: 19, merchant: "Amazon", description: "AMZN MKTP US*8H1", cents: -6420, account: "orchard", category: "shopping"),
        Seed(daysAgo: 46, hour: 21, merchant: "Lyft", description: "LYFT *RIDE FRI 9PM", cents: -2210, account: "orchard", category: "transport"),
        Seed(daysAgo: 48, hour: 5, merchant: "Interest Paid", description: "INTEREST PAYMENT", cents: 1190, account: "savings", category: "income", kind: .income),
        Seed(daysAgo: 50, hour: 20, merchant: "Blue Bottle Coffee", description: "BLUE BOTTLE COFFEE #112 SF CA", cents: -725, account: "orchard", category: "dining", also: ["coffee"]),
        Seed(daysAgo: 52, hour: 10, merchant: "Water Utility", description: "CITY WATER UTIL", cents: -3640, account: "checking", category: "utilities"),
        Seed(daysAgo: 55, hour: 16, merchant: "Apple iCloud", description: "APPLE.COM/BILL", cents: -299, account: "summit", category: "subscriptions"),
        Seed(daysAgo: 58, hour: 9, merchant: "Caltrain", description: "CALTRAIN CLIPPER", cents: -950, account: "orchard", category: "transport"),
    ]

    private static func makeTransactions(now: Date, calendar: Calendar) -> [Transaction] {
        let today = calendar.startOfDay(for: now)
        return seeds.enumerated().map { index, seed in
            let day = calendar.date(byAdding: .day, value: -seed.daysAgo, to: today) ?? today
            var date = calendar.date(byAdding: .hour, value: seed.hour, to: day) ?? day
            // Never place a mock transaction in the future (keeps "today" rows valid early in the day).
            if date > now { date = now }
            return Transaction(
                simplefinId: String(format: "TRN-mock-%03d", index + 1),
                accountID: accountID(seed.account),
                amount: cents(seed.cents),
                currencyCode: "USD",
                postedDate: date,
                isPending: seed.pending,
                merchant: seed.merchant,
                originalDescription: seed.description,
                tags: ([seed.category].compactMap { $0 } + seed.also).map {
                    TaggedAssignment(tagID: categoryID($0), source: seed.suggested ? .suggestion : .rule)
                },
                kind: seed.kind,
                notes: nil
            )
        }
    }

    /// Noon on the first day of the month before last, so that month is always offered for comparison and its
    /// total to date is never empty.
    private static func makeOlderTransaction(now: Date, calendar: Calendar) -> Transaction {
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        let earlier = calendar.date(byAdding: .month, value: -2, to: monthStart) ?? monthStart
        return Transaction(
            simplefinId: "TRN-mock-older",
            accountID: accountID("orchard"),
            amount: cents(-3150),
            currencyCode: "USD",
            postedDate: calendar.date(byAdding: .hour, value: 12, to: earlier) ?? earlier,
            isPending: false,
            merchant: "Corner Bistro",
            originalDescription: "CORNER BISTRO",
            tags: [TaggedAssignment(tagID: categoryID("dining"), source: .rule)],
            kind: .regular,
            notes: nil
        )
    }

    // MARK: Net-worth history

    /// 365 daily points, ascending, ending today at exactly `netWorth`. Deterministic (no RNG).
    private static func makeHistory(netWorth: Decimal, now: Date, calendar: Calendar) -> [BalancePoint] {
        let today = calendar.startOfDay(for: now)
        let current = Double(truncating: netWorth as NSDecimalNumber)
        return stride(from: 364, through: 0, by: -1).map { daysAgo in
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            let t = Double(daysAgo)
            let trend = 1.0 - 0.14 * (t / 364.0)
            let wiggle = 650.0 * sin(t / 6.0) + 380.0 * sin(t / 23.0)
            let value = daysAgo == 0 ? netWorth : Decimal(current * trend + wiggle)
            return BalancePoint(date: date, value: value)
        }
    }
}
