import Foundation
import Testing
@testable import AnyFinance

// Hermetic Splitwise rig: a fake HTTP door that answers from per-path queues (and records every request), an
// in-memory "Keychain", and a sleeper that doesn't sleep. Every key here is obviously fake; nothing touches the
// network or the real Keychain.

enum SplitwiseTestData {
    static let key = "FAKE-SPLITWISE-KEY-123"
    static let meID = 111
    static let alexID = 222
    static let samID = 333
    static let apartmentID = 501
    /// The demo link's expense (MockData): "Din Tai Fung", already in Splitwise.
    static let demoExpenseID = 4_200_001
}

final class SplitwiseFakeServer: HTTPPerforming, @unchecked Sendable {
    struct Reply {
        var status: Int
        var body: Data
        var headers: [String: String]
    }

    private let lock = NSLock()
    private var queues: [String: [Reply]] = [:]
    private var recorded: [URLRequest] = []
    /// When set, every request throws this (offline).
    var failure: (any Error)?

    private static func key(_ path: String) -> String { "/api/v3.0/\(path)" }

    func enqueue(_ path: String, status: Int = 200, fixture: String, headers: [String: String] = [:]) throws {
        let body = try Fixture.data(fixture)
        lock.withLock { queues[Self.key(path), default: []].append(Reply(status: status, body: body, headers: headers)) }
    }

    func enqueue(_ path: String, status: Int, body: String, headers: [String: String] = [:]) {
        lock.withLock {
            queues[Self.key(path), default: []].append(Reply(status: status, body: Data(body.utf8), headers: headers))
        }
    }

    var requests: [URLRequest] { lock.withLock { recorded } }
    func requests(_ path: String) -> [URLRequest] { requests.filter { $0.url?.path == Self.key(path) } }
    var paths: [String] { requests.compactMap { $0.url?.path.replacingOccurrences(of: "/api/v3.0/", with: "") } }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let reply: Reply = try lock.withLock {
            recorded.append(request)
            if let failure { throw failure }
            let path = request.url?.path ?? ""
            guard var queue = queues[path], !queue.isEmpty else { return Reply(status: 500, body: Data(), headers: [:]) }
            let first = queue.removeFirst()
            queues[path] = queue
            return first
        }
        let url = request.url ?? URL(fileURLWithPath: "/")
        guard let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers) else {
            throw URLError(.badServerResponse)
        }
        return (reply.body, response)
    }
}

final class SleepRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [TimeInterval] = []
    var seconds: [TimeInterval] { lock.withLock { values } }
    func record(_ value: TimeInterval) { lock.withLock { values.append(value) } }
}

struct SplitwiseRig {
    let server = SplitwiseFakeServer()
    let secrets = InMemorySplitwiseStore()
    let sleeps = SleepRecorder()

    func client(key: String = SplitwiseTestData.key) throws -> SplitwiseClient {
        var client = SplitwiseClient(http: server, apiKey: try #require(SplitwiseAPIKey(key)))
        let sleeps = self.sleeps
        client.sleep = { sleeps.record($0) }
        return client
    }

    @MainActor
    func controller(connected: Bool = false) throws -> SplitwiseController {
        if connected {
            try secrets.saveKey(try #require(SplitwiseAPIKey(SplitwiseTestData.key)))
            try secrets.saveProfile(SplitwiseProfile(id: SplitwiseTestData.meID, displayName: "Test Person"))
        }
        let server = self.server
        let sleeps = self.sleeps
        return SplitwiseController(secrets: secrets, makeClient: { key in
            var client = SplitwiseClient(http: server, apiKey: key)
            client.sleep = { sleeps.record($0) }
            return client
        })
    }

    static func json(_ request: URLRequest) throws -> [String: Any] {
        let body = try #require(request.httpBody)
        return (try JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
    }
}

/// A fixed calendar so date strings are the same on every machine.
func splitwiseCalendar(_ zone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
    return calendar
}
