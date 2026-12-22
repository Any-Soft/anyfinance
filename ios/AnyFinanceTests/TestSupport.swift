import Foundation
@testable import AnyFinance

// Shared fakes and fixtures. Nothing here talks to the network, the real Keychain, or a real SimpleFIN
// account. All credentials/URLs are obviously fake (`.example` hosts, TESTUSER/TESTPASS).

enum TestData {
    /// Public, reusable demo token from the SimpleFIN protocol docs (a claim URL, not a credential).
    static let demoToken = "aHR0cHM6Ly9icmlkZ2Uuc2ltcGxlZmluLm9yZy9zaW1wbGVmaW4vY2xhaW0vZGVtbw=="
    static let demoClaimURL = "https://bridge.simplefin.org/simplefin/claim/demo"
    /// Fake access URL, shaped like the real thing.
    static let accessURLString = "https://TESTUSER:TESTPASS@bridge.example/simplefin"
    static let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    static func base64(_ text: String) -> String { Data(text.utf8).base64EncodedString() }

    static func accessURL() throws -> SimpleFINAccessURL {
        guard let url = SimpleFINAccessURL(parsing: accessURLString) else { throw FixtureError.invalid }
        return url
    }
}

enum FixtureError: Error { case missing(String), invalid }

enum Fixture {
    private final class BundleToken {}

    static func data(_ name: String) throws -> Data {
        let bundle = Bundle(for: BundleToken.self)
        guard
            let url = bundle.url(forResource: name, withExtension: "json")
                ?? bundle.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
        else { throw FixtureError.missing(name) }
        return try Data(contentsOf: url)
    }

    static func accountSet(_ name: String) throws -> SFAccountSet {
        try SimpleFINParser.parse(data(name))
    }
}

/// Fake `HTTPPerforming`: records requests and answers from a closure. Never touches the network.
final class FakeHTTP: HTTPPerforming, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (status: Int, body: Data)

    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    private let handler: Handler

    init(_ handler: @escaping Handler) { self.handler = handler }

    /// Always answers `status` with `body`.
    convenience init(status: Int = 200, body: Data = Data()) {
        self.init { _ in (status, body) }
    }

    var requests: [URLRequest] { lock.withLock { recorded } }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { recorded.append(request) }
        let result = try handler(request)
        let url = request.url ?? URL(fileURLWithPath: "/")
        guard let response = HTTPURLResponse(
            url: url, statusCode: result.status, httpVersion: "HTTP/1.1", headerFields: nil
        ) else { throw URLError(.badServerResponse) }
        return (result.body, response)
    }
}

/// A clock tests can move forward.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date = TestData.t0) { current = start }

    var now: Date { lock.withLock { current } }
    func advance(_ seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
    var asClosure: @Sendable () -> Date { { [self] in now } }
}
