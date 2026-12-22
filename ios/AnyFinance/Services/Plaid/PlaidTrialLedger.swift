import Foundation

/// A Trial-plan Plaid Dashboard shows a 20-connection allocation (observed November 15, 2026).
/// `/item/remove` does not free a slot, and Sandbox Items never count (docs/plaid-notes.md §10).
///
/// So this is an append-only set of Production `item_id`s ever created on this device. Nothing here ever removes
/// an entry; "remove" in the UI deletes the Item and its token, not the ledger row. A set (not a bare integer)
/// makes recording idempotent.
///
/// The Plaid Dashboard homepage count is the source of truth. If this ledger is ever lost the app under-counts.
struct PlaidTrialLedger: Codable, Hashable, Sendable {
    static let limit = 20

    private(set) var productionItemIDs: Set<String> = []

    init() {}

    var used: Int { productionItemIDs.count }
    var remaining: Int { max(Self.limit - used, 0) }
    var isFull: Bool { used >= Self.limit }

    /// Call only after a SUCCESSFUL Production `/item/public_token/exchange`.
    mutating func recordProductionItem(_ itemID: String) {
        productionItemIDs.insert(itemID)
    }
}

/// What the UI must do before starting Link.
enum PlaidLinkGate: Equatable, Sendable {
    /// Sandbox: no confirmation, no slot used.
    case allowed
    /// Production: ask first. `isLastSlot` marks the final available Item.
    case confirm(used: Int, isLastSlot: Bool)
    /// Production with all Trial slots used.
    case blocked(used: Int)

    static func evaluate(environment: PlaidEnvironment, ledger: PlaidTrialLedger) -> PlaidLinkGate {
        guard environment.countsAgainstTrial else { return .allowed }
        if ledger.isFull { return .blocked(used: ledger.used) }
        return .confirm(used: ledger.used, isLastSlot: ledger.used == PlaidTrialLedger.limit - 1)
    }

    /// Text for the confirmation dialog.
    static func confirmationMessage(used: Int, isLastSlot: Bool) -> String {
        var text = "This uses one of your \(PlaidTrialLedger.limit) lifetime Trial slots (\(used) of \(PlaidTrialLedger.limit) used). "
            + "Removing the Item later will NOT free the slot."
        if isLastSlot {
            text += " This is your last slot."
        }
        return text + " Continue?"
    }

    static let blockedMessage =
        "All \(PlaidTrialLedger.limit) Trial slots are used. Removing an Item does not free a slot. "
        + "Check the Plaid Dashboard for the authoritative count, or upgrade your Plaid plan (which ends the Trial)."
}
