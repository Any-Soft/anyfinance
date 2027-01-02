import Foundation

/// `GET {accessUrl}/accounts?start-date=&end-date=&pending=1` and parse the result.
///
/// - HTTPS only (the access URL type can't hold anything else).
/// - Basic auth via an `Authorization` header built from the access URL; credentials never appear
///   in the request URL, and nothing here logs a URL or header.
/// - Enforces the local daily cap: reserves a slot before the network (refusing if none is free), then
///   records it only when a call was actually made. Cancellations and obvious never-connected errors release it.
/// - 200 → parsed; 402 → `.paymentRequired`; 403 → `.authFailed`; others → `.badStatus`.
struct SimpleFINClient: Sendable {
    let http: any HTTPPerforming
    let limiter: RequestRateLimiter
    var now: @Sendable () -> Date = { Date() }
    /// `version=` query value. nil (default) sends none; v2 is parsed either way.
    /// [UNVERIFIED] whether the bridge needs/accepts `version=2`; leave nil until checked against live data.
    var requestedVersion: Int?

    func fetchAccounts(
        accessURL: SimpleFINAccessURL,
        startDate: Date,
        endDate: Date,
        includePending: Bool = true
    ) async throws -> SFAccountSet {
        guard let request = Self.makeRequest(
            accessURL: accessURL,
            startDate: startDate,
            endDate: endDate,
            includePending: includePending,
            version: requestedVersion
        ) else {
            throw SimpleFINFetchError.invalidAccessURL
        }

        // Reserved before the await below, so overlapping calls can't all pass on the same free slot.
        if let refusal = await limiter.reserveRequest(at: now()) {
            throw SimpleFINFetchError.rateLimited(nextAllowed: refusal.nextAllowed)
        }

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await http.perform(request)
        } catch is CancellationError {
            await limiter.releaseReservation()
            throw CancellationError()
        } catch let error as URLError {
            let reached = Self.mayHaveReachedServer(error)
            if reached {
                await limiter.recordReservedRequest(at: now())
            } else {
                await limiter.releaseReservation()
            }
            throw SimpleFINFetchError.network(mayHaveReachedServer: reached)
        } catch {
            await limiter.releaseReservation()
            throw SimpleFINFetchError.network(mayHaveReachedServer: false)
        }

        // Any HTTP response (even an error status) used one of the server's requests.
        await limiter.recordReservedRequest(at: now())

        switch response.statusCode {
        case 200:
            return try SimpleFINParser.parse(data)
        case 402:
            throw SimpleFINFetchError.paymentRequired
        case 403:
            throw SimpleFINFetchError.authFailed
        default:
            throw SimpleFINFetchError.badStatus(response.statusCode)
        }
    }

    // MARK: Request building (internal for tests)

    static func makeRequest(
        accessURL: SimpleFINAccessURL,
        startDate: Date,
        endDate: Date,
        includePending: Bool,
        version: Int?
    ) -> URLRequest? {
        guard var components = URLComponents(url: accessURL.baseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        components.path = path + "/accounts"

        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "start-date", value: String(Int(startDate.timeIntervalSince1970))))
        items.append(URLQueryItem(name: "end-date", value: String(Int(endDate.timeIntervalSince1970))))
        if includePending {
            items.append(URLQueryItem(name: "pending", value: "1"))
        }
        if let version {
            items.append(URLQueryItem(name: "version", value: String(version)))
        }
        components.queryItems = items

        guard let url = components.url, url.scheme?.lowercased() == "https" else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(accessURL.authorizationHeaderValue, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 60
        return request
    }

    /// Errors that clearly mean the request never left the device, so it shouldn't use up a slot.
    /// Timeouts and dropped connections might have reached the server, so they do count.
    static func mayHaveReachedServer(_ error: URLError) -> Bool {
        switch error.code {
        case .notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost,
            .appTransportSecurityRequiresSecureConnection, .unsupportedURL, .badURL,
            .internationalRoamingOff, .dataNotAllowed, .cancelled:
            false
        default:
            true
        }
    }
}
