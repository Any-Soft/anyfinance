import Foundation

enum AmountKind: Hashable, Sendable {
    /// Transaction amounts: outflows show as a plain magnitude, inflows get a leading "+"
    /// (design-spec §9.1: signs and position, never red/green).
    case transaction
    /// Transfers use an inline symbol, not the income plus sign.
    case transfer
    /// Balances: negative values get a leading "−" (U+2212).
    case balance
}

/// Pure formatting, kept out of the view so it is unit-testable with a fixed locale.
enum AmountFormat {
    static let minus = "\u{2212}"

    static func string(
        _ amount: Decimal,
        kind: AmountKind,
        currencyCode: String = "USD",
        fractionDigits: Int = 2,
        locale: Locale = .current
    ) -> String {
        let style = Decimal.FormatStyle.Currency(code: currencyCode, locale: locale)
            .precision(.fractionLength(fractionDigits))
        let body = amount.magnitude.formatted(style)
        switch kind {
        case .transaction:
            return amount > 0 ? "+" + body : body
        case .transfer:
            return body
        case .balance:
            return amount < 0 ? minus + body : body
        }
    }

    /// VoiceOver text. Amounts never rely on color or sign glyphs alone.
    static func spoken(
        _ amount: Decimal,
        kind: AmountKind,
        currencyCode: String = "USD",
        fractionDigits: Int = 2,
        locale: Locale = .current
    ) -> String {
        let style = Decimal.FormatStyle.Currency(code: currencyCode, locale: locale)
            .precision(.fractionLength(fractionDigits))
        let body = amount.magnitude.formatted(style)
        switch kind {
        case .transaction:
            if amount > 0 { return "Received \(body)" }
            if amount < 0 { return "Spent \(body)" }
            return body
        case .transfer:
            if amount > 0 { return "Transferred in \(body)" }
            if amount < 0 { return "Transferred out \(body)" }
            return "Transfer \(body)"
        case .balance:
            return amount < 0 ? "Negative \(body)" : body
        }
    }
}
