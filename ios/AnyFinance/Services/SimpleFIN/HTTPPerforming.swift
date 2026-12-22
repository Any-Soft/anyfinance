import Foundation

/// The only door to the network. Tests inject a fake that returns fixture data; CI never calls SimpleFIN.
protocol HTTPPerforming: Sendable {
    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// `URLSession`-backed client. HTTPS only, no cache, no cookies, and redirects are only followed
/// to the same host over HTTPS (so a hostile redirect can't carry our Authorization header elsewhere).
/// Never logs requests, URLs, or headers.
struct URLSessionHTTPClient: HTTPPerforming {
    private let session: URLSession

    init(session: URLSession = URLSessionHTTPClient.makeSession()) {
        self.session = session
    }

    /// - Parameters:
    ///   - requestTimeout: max idle time between packets.
    ///   - resourceTimeout: max total time for one request. Plaid's `/transactions/refresh` can take 30 s or more,
    ///     so the Plaid client asks for longer limits than SimpleFIN's defaults.
    static func makeSession(requestTimeout: TimeInterval = 45, resourceTimeout: TimeInterval = 90) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = resourceTimeout
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        return URLSession(configuration: configuration)
    }

    /// Client for Plaid: allows a single request up to ~3 minutes (refresh can be slow). Same HTTPS-only,
    /// same-host-redirect rules as the default.
    static func plaid() -> URLSessionHTTPClient {
        URLSessionHTTPClient(session: makeSession(requestTimeout: 120, resourceTimeout: 180))
    }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard request.url?.scheme?.lowercased() == "https" else {
            throw URLError(.appTransportSecurityRequiresSecureConnection)
        }
        let (data, response) = try await session.data(for: request, delegate: RedirectGuard())
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }
}

private final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        guard
            let original = task.originalRequest?.url,
            let target = request.url,
            target.scheme?.lowercased() == "https",
            target.host?.lowercased() == original.host?.lowercased()
        else { return nil }
        return request
    }
}

/// Stand-in for previews and the unconnected demo: always offline, never touches the network.
struct OfflineHTTPClient: HTTPPerforming {
    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        throw URLError(.notConnectedToInternet)
    }
}
