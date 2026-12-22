import Foundation

// Pure split math for Splitwise (docs/splitwise.md §8). Everything is integer cents; nothing here touches the
// network, SwiftUI or SwiftData, so it is tested hermetically and heavily.

enum SplitwiseMoney {
    /// |amount| in whole cents, half away from zero (a transaction is stored as a signed `Decimal`).
    static func cents(fromAmount amount: Decimal) -> Int {
        var value = amount.magnitude * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        return NSDecimalNumber(decimal: rounded).intValue
    }

    /// "12.50": the 2-decimal string Splitwise wants. Locale independent, never scientific.
    static func string(cents: Int) -> String {
        let sign = cents < 0 ? "-" : ""
        let magnitude = abs(cents)
        let fraction = magnitude % 100
        return "\(sign)\(magnitude / 100).\(fraction < 10 ? "0" : "")\(fraction)"
    }

    /// Parses a typed amount ("12", "12.5", "12.50", ".5", "12,50") into hundredths: cents for money, hundredths of a
    /// percent for percentages ("33.33" -> 3333). Nil for blank, negative, more than two decimals, or junk.
    static func parseHundredths(_ text: String) -> Int? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard (1...2).contains(parts.count) else { return nil }
        let whole = parts[0]
        let fraction = parts.count == 2 ? parts[1] : ""
        func isDigits(_ value: String) -> Bool { value.allSatisfy { $0 >= "0" && $0 <= "9" } }
        guard isDigits(whole), isDigits(fraction), fraction.count <= 2, whole.count <= 9,
              !(whole.isEmpty && fraction.isEmpty) else { return nil }
        let units = Int(whole.isEmpty ? "0" : whole) ?? 0
        let hundredths = Int((fraction + "00").prefix(2)) ?? 0
        return units * 100 + hundredths
    }
}

enum SplitwiseSplitMethod: String, CaseIterable, Identifiable, Sendable {
    case equal
    case exact
    case percent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .equal: "Equally"
        case .exact: "Amounts"
        case .percent: "Percent"
        }
    }
}

/// One person's side of an expense, in cents. `paid` sums to the cost (the payer paid it all) and so does `owed`.
struct SplitwiseShare: Hashable, Sendable {
    let userID: Int
    let paidCents: Int
    let owedCents: Int
}

/// Why a split cannot be sent. Messages are plain words; money is formatted by the caller.
enum SplitwiseSplitIssue: Error, Equatable, Sendable {
    case invalidTotal
    case needsAnotherPerson
    case payerNotInSplit
    case invalidAmount
    case invalidPercent
    /// Owed amounts minus the cost: positive = over, negative = short.
    case owedMismatch(difference: Int)
    /// Percentages total, in hundredths of a percent (10000 = 100%).
    case percentMismatch(hundredths: Int)

    func message(format: (Int) -> String) -> String {
        switch self {
        case .invalidTotal: "Enter an amount greater than zero."
        case .needsAnotherPerson: "Pick a group or at least one friend to split with."
        case .payerNotInSplit: "The person who paid must be part of the split."
        case .invalidAmount: "Enter each amount with at most two decimals."
        case .invalidPercent: "Enter each percentage with at most two decimals."
        case .owedMismatch(let difference):
            difference > 0
                ? "Amounts add up to \(format(difference)) too much."
                : "Amounts are \(format(-difference)) short of the total."
        case .percentMismatch(let hundredths):
            "Percentages add up to \(percentText(hundredths)), not 100%."
        }
    }

    private func percentText(_ hundredths: Int) -> String {
        let whole = hundredths / 100
        let fraction = hundredths % 100
        return fraction == 0 ? "\(whole)%" : "\(whole).\(fraction < 10 ? "0" : "")\(fraction)%"
    }
}

struct SplitwiseSplitInput: Sendable {
    var totalCents: Int
    /// Everyone in the expense, the current user included, each once. Order is the order of `users__{i}__…`.
    var participantIDs: [Int]
    var payerID: Int
    var method: SplitwiseSplitMethod
    /// Typed amounts / percentages by user id; a blank or missing entry is zero.
    var exactText: [Int: String] = [:]
    var percentText: [Int: String] = [:]
}

enum SplitwiseSplitCalculator {
    /// Leftover cents go one each to the payer first, then to the others by ascending user id (docs/splitwise.md §8).
    static func leftoverOrder(participantIDs: [Int], payerID: Int) -> [Int] {
        let others = participantIDs.filter { $0 != payerID }.sorted()
        return participantIDs.contains(payerID) ? [payerID] + others : others
    }

    /// `total` split `n` ways: everyone gets the floor, the first `total % n` people in `leftoverOrder` get one more.
    static func equalOwed(totalCents: Int, participantIDs: [Int], payerID: Int) -> [Int: Int] {
        let order = leftoverOrder(participantIDs: participantIDs, payerID: payerID)
        guard !order.isEmpty else { return [:] }
        let base = totalCents / order.count
        let extra = totalCents % order.count
        var owed: [Int: Int] = [:]
        for (index, id) in order.enumerated() { owed[id] = base + (index < extra ? 1 : 0) }
        return owed
    }

    /// Floor of each person's percentage of the total, then the cents lost to rounding go one each, in
    /// `leftoverOrder`, to people who have a nonzero percentage. `hundredths` must already total 10000.
    static func percentOwed(totalCents: Int, hundredths: [Int: Int], participantIDs: [Int], payerID: Int) -> [Int: Int] {
        var owed: [Int: Int] = [:]
        for id in participantIDs { owed[id] = totalCents * (hundredths[id] ?? 0) / 10_000 }
        var leftover = totalCents - owed.values.reduce(0, +)
        let eligible = leftoverOrder(participantIDs: participantIDs, payerID: payerID).filter { (hundredths[$0] ?? 0) > 0 }
        guard !eligible.isEmpty else { return owed }
        var index = 0
        while leftover > 0 {
            owed[eligible[index % eligible.count], default: 0] += 1
            leftover -= 1
            index += 1
        }
        return owed
    }

    /// The shares to send, or the first reason they can't be. Paid shares: the payer paid the whole cost.
    static func shares(for input: SplitwiseSplitInput) -> Result<[SplitwiseShare], SplitwiseSplitIssue> {
        guard input.totalCents > 0 else { return .failure(.invalidTotal) }
        let ids = input.participantIDs
        guard Set(ids).count >= 2 else { return .failure(.needsAnotherPerson) }
        guard ids.contains(input.payerID) else { return .failure(.payerNotInSplit) }

        let owed: [Int: Int]
        switch input.method {
        case .equal:
            owed = equalOwed(totalCents: input.totalCents, participantIDs: ids, payerID: input.payerID)
        case .exact:
            var amounts: [Int: Int] = [:]
            for id in ids {
                let text = (input.exactText[id] ?? "").trimmingCharacters(in: .whitespaces)
                if text.isEmpty { amounts[id] = 0; continue }
                guard let cents = SplitwiseMoney.parseHundredths(text) else { return .failure(.invalidAmount) }
                amounts[id] = cents
            }
            let difference = amounts.values.reduce(0, +) - input.totalCents
            guard difference == 0 else { return .failure(.owedMismatch(difference: difference)) }
            owed = amounts
        case .percent:
            var percents: [Int: Int] = [:]
            for id in ids {
                let text = (input.percentText[id] ?? "").trimmingCharacters(in: .whitespaces)
                if text.isEmpty { percents[id] = 0; continue }
                guard let value = SplitwiseMoney.parseHundredths(text) else { return .failure(.invalidPercent) }
                percents[id] = value
            }
            let total = percents.values.reduce(0, +)
            guard total == 10_000 else { return .failure(.percentMismatch(hundredths: total)) }
            owed = percentOwed(
                totalCents: input.totalCents, hundredths: percents, participantIDs: ids, payerID: input.payerID
            )
        }

        let shares = ids.map { id in
            SplitwiseShare(
                userID: id, paidCents: id == input.payerID ? input.totalCents : 0, owedCents: owed[id] ?? 0
            )
        }
        // Belt and braces: by construction both columns sum to the cost.
        guard shares.reduce(0, { $0 + $1.owedCents }) == input.totalCents,
              shares.reduce(0, { $0 + $1.paidCents }) == input.totalCents
        else { return .failure(.owedMismatch(difference: shares.reduce(0) { $0 + $1.owedCents } - input.totalCents)) }
        return .success(shares)
    }
}
