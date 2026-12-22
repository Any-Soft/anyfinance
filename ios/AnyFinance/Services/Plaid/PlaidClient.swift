import Foundation

// MARK: - Request bodies
//
// Encoded with `.convertToSnakeCase` (`clientUserId` -> `client_user_id`). Credentials are NOT in the body: they go
// in the `PLAID-CLIENT-ID` / `PLAID-SECRET` headers (Plaid accepts either), so a body is never a credential dump.
// `access_token` and `public_token` are in bodies by Plaid's design; bodies are never logged.

struct PlaidLinkTokenRequest: Encodable, Equatable, Sendable {
    struct User: Encodable, Equatable, Sendable {
        var clientUserId: String
    }

    struct TransactionsOptions: Encodable, Equatable, Sendable {
        var daysRequested: Int
    }

    var clientName: String
    var language: String
    var countryCodes: [String]
    var user: User
    /// Initial link only. Absent in update mode.
    var products: [String]?
    var transactions: TransactionsOptions?
    /// Update mode only: the existing Item's access token.
    var accessToken: String?
    /// Required for OAuth institutions. Omitted when the user hasn't set one yet.
    var redirectUri: String?

    /// `redirectURI` is passed through exactly as typed in Settings (no query, no wildcard); empty = omitted.
    /// There is deliberately no `webhook`: this app has no server.
    static func initial(userID: String, redirectURI: String) -> PlaidLinkTokenRequest {
        PlaidLinkTokenRequest(
            clientName: "AnyFinance",
            language: "en",
            countryCodes: ["US"],
            user: User(clientUserId: userID),
            products: ["transactions"],
            transactions: TransactionsOptions(daysRequested: 90),
            accessToken: nil,
            redirectUri: redirectURI.isEmpty ? nil : redirectURI
        )
    }

    /// Update mode (`ITEM_LOGIN_REQUIRED`): the Item's access token, NO products, same redirect URI.
    /// The access token does not change afterwards (docs/plaid-notes.md §9).
    static func update(userID: String, redirectURI: String, accessToken: PlaidSecret) -> PlaidLinkTokenRequest {
        PlaidLinkTokenRequest(
            clientName: "AnyFinance",
            language: "en",
            countryCodes: ["US"],
            user: User(clientUserId: userID),
            products: nil,
            transactions: nil,
            accessToken: accessToken.reveal(),
            redirectUri: redirectURI.isEmpty ? nil : redirectURI
        )
    }
}

/// The update-mode request carries an access token, so it never prints one.
extension PlaidLinkTokenRequest: CustomStringConvertible, CustomDebugStringConvertible {
    var description: String { "PlaidLinkTokenRequest(redacted)" }
    var debugDescription: String { description }
}

private struct PublicTokenBody: Encodable { var publicToken: String }
private struct AccessTokenBody: Encodable { var accessToken: String }

private struct SyncBody: Encodable {
    struct Options: Encodable { var includePersonalFinanceCategory: Bool }
    var accessToken: String
    var cursor: String?
    var count: Int
    var options: Options
}

// MARK: - Client

/// Calls Plaid's HTTPS API through `HTTPPerforming` (tests inject a fake; CI never reaches the network).
///
/// - All requests are `POST` JSON to the environment's host. TLS 1.2+, no certificate pinning.
/// - Never logs a request, URL, header or body.
/// - Non-2xx answers become `PlaidError.api` (error type + code only) or `.badStatus`.
struct PlaidClient: Sendable {
    static let defaultTimeout: TimeInterval = 60
    /// `/transactions/refresh` is typically < 10 s but can take 30 s or more (docs/plaid-notes.md §6).
    static let refreshTimeout: TimeInterval = 120
    static let syncPageSize = 500

    let http: any HTTPPerforming
    let environment: PlaidEnvironment
    let credentials: PlaidClientCredentials

    // MARK: Link + Item

    func createLinkToken(_ body: PlaidLinkTokenRequest) async throws -> PlaidLinkTokenResponse {
        try await call("/link/token/create", body)
    }

    func exchangePublicToken(_ publicToken: PlaidSecret) async throws -> PlaidExchangeResponse {
        try await call("/item/public_token/exchange", PublicTokenBody(publicToken: publicToken.reveal()))
    }

    func removeItem(accessToken: PlaidSecret) async throws {
        _ = try await send("/item/remove", AccessTokenBody(accessToken: accessToken.reveal()), timeout: Self.defaultTimeout)
    }

    /// Sandbox only. Forces `ITEM_LOGIN_REQUIRED` so update mode can be tested.
    func sandboxResetLogin(accessToken: PlaidSecret) async throws {
        _ = try await send("/sandbox/item/reset_login", AccessTokenBody(accessToken: accessToken.reveal()), timeout: Self.defaultTimeout)
    }

    // MARK: Transactions

    /// One page. `cursor == nil` on the first call ever.
    func syncTransactions(accessToken: PlaidSecret, cursor: String?) async throws -> PlaidSyncResponse {
        let body = SyncBody(
            accessToken: accessToken.reveal(),
            cursor: cursor,
            count: Self.syncPageSize,
            options: .init(includePersonalFinanceCategory: true)
        )
        return try await call("/transactions/sync", body)
    }

    func refreshTransactions(accessToken: PlaidSecret) async throws {
        _ = try await send("/transactions/refresh", AccessTokenBody(accessToken: accessToken.reveal()), timeout: Self.refreshTimeout)
    }

    // MARK: Accounts

    func balances(accessToken: PlaidSecret) async throws -> PlaidAccountsResponse {
        try await call("/accounts/balance/get", AccessTokenBody(accessToken: accessToken.reveal()))
    }

    // MARK: Plumbing (internal for tests)

    func makeRequest(path: String, body: Data, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: environment.baseURL.appending(path: path))
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(credentials.clientID.reveal(), forHTTPHeaderField: "PLAID-CLIENT-ID")
        request.setValue(credentials.secret.reveal(), forHTTPHeaderField: "PLAID-SECRET")
        return request
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    private func call<Body: Encodable, Response: Decodable>(
        _ path: String, _ body: Body, timeout: TimeInterval = PlaidClient.defaultTimeout
    ) async throws -> Response {
        let data = try await send(path, body, timeout: timeout)
        do {
            return try Self.decoder().decode(Response.self, from: data)
        } catch {
            throw PlaidError.malformedResponse
        }
    }

    private func send<Body: Encodable>(_ path: String, _ body: Body, timeout: TimeInterval) async throws -> Data {
        let encoded: Data
        do {
            encoded = try Self.encoder().encode(body)
        } catch {
            throw PlaidError.malformedResponse
        }
        let request = makeRequest(path: path, body: encoded, timeout: timeout)

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await http.perform(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw PlaidError.network
        }

        guard (200..<300).contains(response.statusCode) else {
            throw Self.error(status: response.statusCode, body: data)
        }
        return data
    }

    private struct ErrorBody: Decodable {
        var errorType: String?
        var errorCode: String?
    }

    static func error(status: Int, body: Data) -> PlaidError {
        if let parsed = try? decoder().decode(ErrorBody.self, from: body), let code = parsed.errorCode {
            return .api(PlaidAPIError(httpStatus: status, errorType: parsed.errorType ?? "UNKNOWN", errorCode: code))
        }
        return .badStatus(status)
    }
}
