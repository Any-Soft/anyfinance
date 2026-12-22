import Foundation
import SwiftData
@testable import AnyFinance

// Hermetic Plaid test rig: fake HTTP (queued fixture responses per path), in-memory SwiftData, in-memory
// "Keychain". Every credential here is obviously fake. Nothing touches the network or the real Keychain.

enum PlaidTestData {
    static let clientID = "FAKE_CLIENT_ID"
    static let secret = "FAKE_SECRET"
    static let accessToken = "FAKE-ACCESS-TOKEN-1"
    static let publicToken = "FAKE-PUBLIC-TOKEN-1"
    static let itemID = "item-test-1"
    static let checkingKey = "plaid:acct-1"
}

/// Answers each path from a FIFO queue of fixtures. An unqueued path answers HTTP 500 with an empty body.
final class PlaidFakeServer: @unchecked Sendable {
    private let lock = NSLock()
    private var queues: [String: [(status: Int, body: Data)]] = [:]

    func enqueue(_ path: String, status: Int = 200, _ fixture: String) throws {
        let body = try Fixture.data(fixture)
        lock.withLock { queues[path, default: []].append((status: status, body: body)) }
    }

    func respond(_ request: URLRequest) -> (status: Int, body: Data) {
        let path = request.url?.path ?? ""
        return lock.withLock {
            guard var queue = queues[path], !queue.isEmpty else { return (status: 500, body: Data()) }
            let first = queue.removeFirst()
            queues[path] = queue
            return first
        }
    }

    func makeHTTP() -> FakeHTTP {
        FakeHTTP { [self] request in respond(request) }
    }
}

struct PlaidRig {
    let server = PlaidFakeServer()
    let http: FakeHTTP
    let secrets = InMemoryPlaidSecretStore()
    let settings = InMemoryPlaidSettings()
    let dataStore: FinanceDataStore
    let service: PlaidService
    let clock = TestClock()

    init(environment: PlaidEnvironment = .sandbox, redirectURI: String = "https://example.invalid/plaid/oauth") throws {
        http = server.makeHTTP()
        dataStore = FinanceDataStore(modelContainer: try AppSchema.makeContainer(inMemory: true))
        settings.environment = environment
        settings.redirectURI = redirectURI
        for env in PlaidEnvironment.allCases {
            try secrets.saveCredentials(
                PlaidClientCredentials(clientID: PlaidTestData.clientID, secret: PlaidTestData.secret), for: env
            )
        }
        service = PlaidService(
            secrets: secrets, ledger: secrets, settings: settings, http: http, dataStore: dataStore,
            clock: clock.asClosure
        )
    }

    func requests(_ path: String) -> [URLRequest] { http.requests.filter { $0.url?.path == path } }
    var paths: [String] { http.requests.map { $0.url?.path ?? "" } }

    /// Link an Item through the service (exchange + token + item row).
    @discardableResult
    func linkItem(
        environment: PlaidEnvironment = .sandbox, institution: String = "Plaid Test Bank"
    ) async throws -> PlaidItemInfo {
        try server.enqueue("/item/public_token/exchange", "plaid_exchange")
        let success = PlaidLinkSuccess(
            publicToken: PlaidSecret(PlaidTestData.publicToken), institutionID: "ins_fake", institutionName: institution
        )
        return try await service.completeLink(success, environment: environment)
    }

    static func json(_ request: URLRequest) throws -> [String: Any] {
        let body = try requireData(request.httpBody)
        return (try JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
    }

    static func decode<T: Decodable>(_ type: T.Type, _ fixture: String) throws -> T {
        try PlaidClient.decoder().decode(T.self, from: Fixture.data(fixture))
    }

    static func accountDTO(
        _ id: String, name: String, mask: String? = nil, type: String = "depository", current: Double
    ) throws -> PlaidAccountDTO {
        let maskJSON = mask.map { "\"\($0)\"" } ?? "null"
        let text = """
        {"account_id":"\(id)","name":"\(name)","mask":\(maskJSON),"type":"\(type)","subtype":"checking",
         "balances":{"available":null,"current":\(current),"limit":null,"iso_currency_code":"USD"}}
        """
        return try PlaidClient.decoder().decode(PlaidAccountDTO.self, from: Data(text.utf8))
    }
}

/// `try #require` isn't usable outside a test body in a helper; this is the plain throwing equivalent.
func requireData(_ data: Data?) throws -> Data {
    guard let data else { throw FixtureError.invalid }
    return data
}
