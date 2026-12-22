import Foundation

// Navigation vocabulary, design-spec §5.

/// Primary destinations shared by compact pages and the regular-width sidebar.
enum Destination: String, CaseIterable, Identifiable, Hashable, Sendable {
    case dashboard
    case transactions
    case tags
    case recurring
    case accounts
    case settings

    static let pages: [Destination] = [.dashboard, .transactions, .tags, .recurring, .accounts]

    var pageIndex: Int { Self.pages.firstIndex(of: self) ?? 0 }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .transactions: "Transactions"
        case .accounts: "Accounts"
        case .tags: "Tags"
        case .recurring: "Recurring"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: AFSymbol.dashboard
        case .transactions: AFSymbol.transactions
        case .accounts: AFSymbol.accounts
        case .tags: AFSymbol.tags
        case .recurring: AFSymbol.recurring
        case .settings: AFSymbol.settings
        }
    }
}
