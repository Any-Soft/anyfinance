import FinanceKit
import Foundation

/// The only FinanceKit import in the app. All access is read-only and on-device.
struct FinanceKitClient: WalletClient {
    private let store = FinanceKit.FinanceStore.shared

    func authorization() async throws -> WalletAuthorization {
        guard Self.isAvailable else { return .unavailable }
        return Self.authorization(try await store.authorizationStatus())
    }

    func requestAuthorization() async throws -> WalletAuthorization {
        guard Self.isAvailable else { return .unavailable }
        return Self.authorization(try await store.requestAuthorization())
    }

    private static var isAvailable: Bool {
        // FinanceKit authorization traps in unsigned Simulator builds. Real Wallet data is device-only.
        #if targetEnvironment(simulator)
        false
        #else
        FinanceKit.FinanceStore.isDataAvailable(.financialData)
        #endif
    }

    private static func authorization(_ status: FinanceKit.AuthorizationStatus) -> WalletAuthorization {
        switch status {
        case .authorized: .authorized
        case .denied: .denied
        case .notDetermined: .notDetermined
        @unknown default: .unavailable
        }
    }

    func accounts() async throws -> [WalletAccount] {
        try await store.accounts(query: AccountQuery()).map { account in
            let type: AccountType
            switch account {
            case .liability: type = .creditCard
            case .asset:
                type = account.displayName.localizedStandardContains("savings") ? .savings : .depository
            @unknown default: type = .other
            }
            return WalletAccount(
                id: account.id, name: account.displayName, institution: account.institutionName,
                currencyCode: account.currencyCode, type: type,
                creditLimit: account.liabilityAccount?.creditInformation.creditLimit?.amount
            )
        }
    }

    func balances() async throws -> [WalletAccount.Balance] {
        try await store.accountBalances(query: AccountBalanceQuery()).compactMap { source -> WalletAccount.Balance? in
            let current: FinanceKit.Balance
            let available: FinanceKit.Balance?
            switch source.currentBalance {
            case .available(let value): current = value; available = value
            case .booked(let value): current = value; available = nil
            case .availableAndBooked(let a, let b): current = b; available = a
            @unknown default: return nil
            }
            return WalletAccount.Balance(
                accountID: source.accountID,
                amount: Self.signed(current.amount.amount, indicator: current.creditDebitIndicator),
                available: available.map { Self.signed($0.amount.amount, indicator: $0.creditDebitIndicator) },
                date: current.asOfDate
            )
        }
    }

    /// Collect every finite history batch before committing data and its cursor together.
    func transactions(accountID: UUID, token: Data?) async throws -> WalletTransaction.Changes {
        let decoded = token.flatMap { try? JSONDecoder().decode(FinanceKit.FinanceStore.HistoryToken.self, from: $0) }
        do {
            return try await history(accountID: accountID, token: decoded)
        } catch FinanceError.historyTokenInvalid where decoded != nil {
            return try await history(accountID: accountID, token: nil)
        }
    }

    private func history(accountID: UUID, token: FinanceKit.FinanceStore.HistoryToken?) async throws -> WalletTransaction.Changes {
        var result = WalletTransaction.Changes(replacesHistory: token == nil)
        var rows: [UUID: WalletTransaction] = [:]
        for try await page in store.transactionHistory(forAccountID: accountID, since: token, isMonitoring: false) {
            try Task.checkCancellation()
            for source in page.inserted + page.updated {
                if source.status == .rejected {
                    rows[source.id] = nil
                    result.deleted.insert(source.id)
                } else {
                    rows[source.id] = Self.transaction(source)
                    result.deleted.remove(source.id)
                }
            }
            for id in page.deleted { rows[id] = nil; result.deleted.insert(id) }
            result.token = try JSONEncoder().encode(page.newToken)
        }
        result.upserted = Array(rows.values)
        return result
    }

    static func signed(_ amount: Decimal, indicator: FinanceKit.CreditDebitIndicator) -> Decimal {
        let magnitude = amount < 0 ? -amount : amount
        return indicator == .debit ? -magnitude : magnitude
    }

    static func kind(_ type: FinanceKit.TransactionType, amount: Decimal) -> TransactionKind {
        switch type {
        case .transfer, .loan: .transfer
        case .refund, .adjustment: .regular
        default: amount > 0 ? .income : .regular
        }
    }

    private static func transaction(_ source: FinanceKit.Transaction) -> WalletTransaction {
        let amount = signed(source.transactionAmount.amount, indicator: source.creditDebitIndicator)
        let name = source.merchantName.flatMap { $0.isEmpty ? nil : $0 } ?? source.transactionDescription
        return WalletTransaction(
            id: source.id, accountID: source.accountID, amount: amount,
            currencyCode: source.transactionAmount.currencyCode, date: source.transactionDate,
            postedDate: source.postedDate, merchant: MerchantNameCleaner.clean(name),
            description: source.originalTransactionDescription.isEmpty ? source.transactionDescription : source.originalTransactionDescription,
            isPending: source.status != .booked, kind: kind(source.transactionType, amount: amount)
        )
    }
}
