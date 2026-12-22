import Foundation

/// Parses a SimpleFIN `/accounts` body. Supports both shapes at once:
/// - v1 Account Set: `errors: [String]`, `accounts[].org`
/// - v2: `errlist: [{code,msg,conn_id?,account_id?}]`, `connections[]`, `accounts[].conn_id`
///
/// Money is parsed from its decimal string into `Decimal` exactly. (JSON numbers are tolerated as a
/// fallback for sloppy servers; the protocol says strings.) Every server-supplied message is sanitized
/// here, so nothing downstream can show an unsanitized string.
enum SimpleFINParser {
    static func parse(_ data: Data) throws -> SFAccountSet {
        let raw: RawSet
        do {
            raw = try JSONDecoder().decode(RawSet.self, from: data)
        } catch {
            throw SimpleFINFetchError.malformedResponse
        }

        let isV2 = raw.connections != nil || raw.errlist != nil
        var connectionsByID: [String: SFInstitution] = [:]
        for connection in raw.connections ?? [] {
            connectionsByID[connection.connID.value] = SFInstitution(
                key: connection.connID.value,
                name: connection.orgName?.value.nonBlank ?? connection.name?.value.nonBlank,
                domain: connection.orgID?.value.nonBlank,
                sfinURL: connection.sfinURL?.value.nonBlank,
                url: connection.orgURL?.value.nonBlank
            )
        }

        var messages: [SFServerMessage] = []
        for text in raw.errors ?? [] {
            messages.append(SFServerMessage(code: nil, message: SimpleFINText.sanitize(text)))
        }
        for entry in raw.errlist ?? [] {
            messages.append(
                SFServerMessage(
                    code: entry.code.map { SimpleFINText.sanitize($0.value, maxLength: 60) },
                    message: SimpleFINText.sanitize(entry.msg?.value ?? ""),
                    connectionID: entry.connID?.value,
                    accountID: entry.accountID?.value
                )
            )
        }

        let accounts = (raw.accounts ?? []).map { account -> SFAccount in
            let connectionID = account.connID?.value
            let institution: SFInstitution?
            if let connectionID, let fromConnection = connectionsByID[connectionID] {
                institution = fromConnection
            } else if let org = account.org {
                institution = org.institution
            } else if let connectionID {
                institution = SFInstitution(key: connectionID, name: nil, domain: nil, sfinURL: nil, url: nil)
            } else {
                institution = nil
            }
            return SFAccount(
                id: account.id.value,
                connectionID: connectionID,
                institution: institution,
                name: SimpleFINText.tidy(account.name?.value ?? "", maxLength: 200),
                currency: account.currency?.value.nonBlank ?? "USD",
                balance: account.balance.value,
                availableBalance: account.availableBalance?.value,
                balanceDate: account.balanceDate?.date,
                transactions: (account.transactions ?? []).map { transaction in
                    SFTransaction(
                        id: transaction.id.value,
                        posted: transaction.posted?.date,
                        amount: transaction.amount.value,
                        description: SimpleFINText.tidy(transaction.description ?? ""),
                        transactedAt: transaction.transactedAt?.date,
                        pending: transaction.pending?.value ?? false
                    )
                }
            )
        }

        return SFAccountSet(protocolVersion: isV2 ? 2 : 1, messages: messages, accounts: accounts)
    }
}

// MARK: - Raw decoding

private extension String {
    var nonBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private struct RawSet: Decodable {
    var errors: [String]?
    var errlist: [RawError]?
    var connections: [RawConnection]?
    var accounts: [RawAccount]?
}

private struct RawError: Decodable {
    var code: FlexString?
    var msg: FlexString?
    var connID: FlexString?
    var accountID: FlexString?

    enum CodingKeys: String, CodingKey {
        case code, msg
        case connID = "conn_id"
        case accountID = "account_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try? c.decodeIfPresent(FlexString.self, forKey: .code)
        msg = try? c.decodeIfPresent(FlexString.self, forKey: .msg)
        connID = try? c.decodeIfPresent(FlexString.self, forKey: .connID)
        accountID = try? c.decodeIfPresent(FlexString.self, forKey: .accountID)
    }
}

private struct RawConnection: Decodable {
    var connID: FlexString
    var name: FlexString?
    var orgID: FlexString?
    var orgName: FlexString?
    var orgURL: FlexString?
    var sfinURL: FlexString?

    enum CodingKeys: String, CodingKey {
        case name
        case connID = "conn_id"
        case orgID = "org_id"
        case orgName = "org_name"
        case orgURL = "org_url"
        case sfinURL = "sfin_url"
    }
}

private struct RawOrg: Decodable {
    var domain: FlexString?
    var name: FlexString?
    var sfinURL: FlexString?
    var url: FlexString?
    var id: FlexString?

    enum CodingKeys: String, CodingKey {
        case domain, name, url, id
        case sfinURL = "sfin-url"
    }

    var institution: SFInstitution? {
        let key = id?.value.nonBlank ?? domain?.value.nonBlank ?? sfinURL?.value.nonBlank
        guard let key else { return nil }
        return SFInstitution(
            key: key,
            name: name?.value.nonBlank,
            domain: domain?.value.nonBlank,
            sfinURL: sfinURL?.value.nonBlank,
            url: url?.value.nonBlank
        )
    }
}

private struct RawAccount: Decodable {
    var id: FlexString
    var connID: FlexString?
    var org: RawOrg?
    var name: FlexString?
    var currency: FlexString?
    var balance: FlexDecimal
    var availableBalance: FlexDecimal?
    var balanceDate: FlexDate?
    var transactions: [RawTransaction]?

    enum CodingKeys: String, CodingKey {
        case id, org, name, currency, balance, transactions
        case connID = "conn_id"
        case availableBalance = "available-balance"
        case balanceDate = "balance-date"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(FlexString.self, forKey: .id)
        connID = try? c.decodeIfPresent(FlexString.self, forKey: .connID)
        org = try? c.decodeIfPresent(RawOrg.self, forKey: .org)
        name = try? c.decodeIfPresent(FlexString.self, forKey: .name)
        currency = try? c.decodeIfPresent(FlexString.self, forKey: .currency)
        balance = try c.decode(FlexDecimal.self, forKey: .balance)
        availableBalance = try? c.decodeIfPresent(FlexDecimal.self, forKey: .availableBalance)
        balanceDate = try? c.decodeIfPresent(FlexDate.self, forKey: .balanceDate)
        transactions = try c.decodeIfPresent([RawTransaction].self, forKey: .transactions)
    }
}

private struct RawTransaction: Decodable {
    var id: FlexString
    var posted: FlexDate?
    var amount: FlexDecimal
    var description: String?
    var transactedAt: FlexDate?
    var pending: FlexBool?

    enum CodingKeys: String, CodingKey {
        case id, posted, amount, description, pending
        case transactedAt = "transacted_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(FlexString.self, forKey: .id)
        posted = try? c.decodeIfPresent(FlexDate.self, forKey: .posted)
        amount = try c.decode(FlexDecimal.self, forKey: .amount)
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        transactedAt = try? c.decodeIfPresent(FlexDate.self, forKey: .transactedAt)
        pending = try? c.decodeIfPresent(FlexBool.self, forKey: .pending)
    }
}

// MARK: Tolerant scalars

private struct FlexString: Decodable {
    let value: String

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let string = try? c.decode(String.self) {
            value = string
        } else if let int = try? c.decode(Int.self) {
            value = String(int)
        } else if let double = try? c.decode(Double.self) {
            value = String(double)
        } else {
            throw DecodingError.typeMismatch(
                String.self, .init(codingPath: decoder.codingPath, debugDescription: "expected a string")
            )
        }
    }
}

/// Exact decimal from a numeric string like "-33.45". Rejects anything that isn't plain digits with
/// one optional sign and one optional dot ("12abc" must not parse as 12).
private struct FlexDecimal: Decodable {
    let value: Decimal

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let string = try? c.decode(String.self) {
            guard let decimal = FlexDecimal.parse(string) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "invalid decimal")
            }
            value = decimal
        } else if let double = try? c.decode(Double.self), double.isFinite,
            let decimal = Decimal(string: String(double), locale: Locale(identifier: "en_US_POSIX"))
        {
            value = decimal
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "invalid decimal")
        }
    }

    static func parse(_ raw: String) -> Decimal? {
        var text = raw.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("+") { text.removeFirst() }
        var digits = 0
        var dots = 0
        for (index, character) in text.enumerated() {
            if character.isASCII, character.isNumber {
                digits += 1
            } else if character == ".", dots == 0 {
                dots += 1
            } else if character == "-", index == 0 {
                continue
            } else {
                return nil
            }
        }
        guard digits > 0 else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }
}

/// Unix epoch seconds as a number or numeric string. 0 means "no date" (pending `posted`).
private struct FlexDate: Decodable {
    let date: Date?

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let seconds: Double
        if let double = try? c.decode(Double.self) {
            seconds = double
        } else if let string = try? c.decode(String.self), let parsed = Double(string) {
            seconds = parsed
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "invalid epoch")
        }
        date = (seconds.isFinite && seconds > 0) ? Date(timeIntervalSince1970: seconds) : nil
    }
}

private struct FlexBool: Decodable {
    let value: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let bool = try? c.decode(Bool.self) {
            value = bool
        } else if let string = try? c.decode(String.self) {
            value = ["true", "1", "yes"].contains(string.lowercased())
        } else if let int = try? c.decode(Int.self) {
            value = int != 0
        } else {
            value = false
        }
    }
}
