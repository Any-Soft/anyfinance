import AppIntents

// The intents are thin: they ask `AppIntentServices` for an answer or hand `AppIntentRouter` a route. The wording and
// the numbers come from the pure types in `IntentSummaries.swift`; navigation is applied by `RootView`.
// Titles, descriptions and phrases never contain amounts, merchants or account names.

/// The main pages an intent can open. Settings is a sheet inside the app and is not offered.
enum IntentDestination: String, AppEnum, CaseIterable, Sendable {
    case dashboard
    case transactions
    case tags
    case recurring
    case accounts

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Page"

    static let caseDisplayRepresentations: [IntentDestination: DisplayRepresentation] = [
        .dashboard: DisplayRepresentation(title: "Dashboard", image: .init(systemName: "square.grid.2x2")),
        .transactions: DisplayRepresentation(title: "Transactions", image: .init(systemName: "list.bullet.rectangle")),
        .tags: DisplayRepresentation(title: "Tags", image: .init(systemName: "tag")),
        .recurring: DisplayRepresentation(title: "Recurring", image: .init(systemName: "repeat")),
        .accounts: DisplayRepresentation(title: "Accounts", image: .init(systemName: "building.columns"))
    ]

    var destination: Destination {
        switch self {
        case .dashboard: .dashboard
        case .transactions: .transactions
        case .tags: .tags
        case .recurring: .recurring
        case .accounts: .accounts
        }
    }
}

struct SpendingThisMonthIntent: AppIntent {
    static let title: LocalizedStringResource = "Spending This Month"
    static let description = IntentDescription(
        "Tells you how much you have spent so far this month and how that compares with the same point last month. Transfers, income and tags left out of spending are not counted."
    )

    @Dependency var services: AppIntentServices

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = await services.spendingText()
        return .result(value: text, dialog: "\(text)")
    }
}

struct UpcomingRecurringIntent: AppIntent {
    static let title: LocalizedStringResource = "Upcoming Recurring Expenses"
    static let description = IntentDescription(
        "Lists the next payments expected from the recurring expenses you track in AnyFinance."
    )

    @Dependency var services: AppIntentServices

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = await services.upcomingRecurringText()
        return .result(value: text, dialog: "\(text)")
    }
}

struct OpenPageIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Page"
    static let description = IntentDescription("Opens AnyFinance on the page you choose.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Page")
    var page: IntentDestination

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$page)")
    }

    @Dependency var services: AppIntentServices

    @MainActor
    func perform() async throws -> some IntentResult {
        services.router.open(.page(page.destination))
        return .result()
    }
}

struct SearchTransactionsIntent: AppIntent {
    static let title: LocalizedStringResource = "Search Transactions"
    static let description = IntentDescription(
        "Opens AnyFinance and searches your transactions by merchant, bank description, tag or account."
    )
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Search", requestValueDialog: "What do you want to search for?")
    var query: String

    static var parameterSummary: some ParameterSummary {
        Summary("Search transactions for \(\.$query)")
    }

    @Dependency var services: AppIntentServices

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let summary = await services.searchSummary(for: query)
        services.router.open(.search(query))
        let text = summary?.text ?? IntentText.unavailable
        return .result(dialog: "\(text)")
    }
}
