import AppIntents

/// The shortcuts Siri, Spotlight, the Shortcuts app and the Action button offer without any setup.
/// Every phrase names the app, and none contains an amount, a merchant or an account.
struct AnyFinanceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SpendingThisMonthIntent(),
            phrases: [
                "How much have I spent this month in \(.applicationName)",
                "Spending this month in \(.applicationName)",
                "\(.applicationName) spending this month"
            ],
            shortTitle: "Spending This Month",
            systemImageName: "chart.line.uptrend.xyaxis"
        )
        AppShortcut(
            intent: UpcomingRecurringIntent(),
            phrases: [
                "Upcoming recurring expenses in \(.applicationName)",
                "What bills are coming up in \(.applicationName)",
                "\(.applicationName) upcoming bills"
            ],
            shortTitle: "Upcoming Recurring",
            systemImageName: "repeat"
        )
        AppShortcut(
            intent: OpenPageIntent(),
            phrases: [
                "Open \(\.$page) in \(.applicationName)",
                "Show \(\.$page) in \(.applicationName)"
            ],
            shortTitle: "Open Page",
            systemImageName: "square.grid.2x2"
        )
        AppShortcut(
            intent: SearchTransactionsIntent(),
            phrases: [
                "Search transactions in \(.applicationName)",
                "Search \(.applicationName) transactions"
            ],
            shortTitle: "Search Transactions",
            systemImageName: "magnifyingglass"
        )
    }
}
