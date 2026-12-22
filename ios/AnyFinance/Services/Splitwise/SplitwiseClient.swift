import Foundation

/// What the app needs from Splitwise. `SplitwiseClient` is the real one; `FakeSplitwiseClient` serves demo mode and
/// previews; tests use the real client over a fake `HTTPPerforming`.
protocol SplitwiseAPI: Sendable {
    func currentUser() async throws -> SplitwiseUser
    /// Real groups only (never Splitwise's "group 0" bucket).
    func groups() async throws -> [SplitwiseGroup]
    func friends() async throws -> [SplitwisePerson]
    func categories() async throws -> [SplitwiseCategory]
    func createExpense(_ request: SplitwiseCreateExpenseRequest) async throws -> SplitwiseCreatedExpense
    func deleteExpense(id: Int) async throws -> SplitwiseDeleteOutcome
}

/// Splitwise Self-Serve API v3.0 through `HTTPPerforming` (tests inject a fake; CI never reaches the network).
///
/// - `Authorization: Bearer <personal API key>`; HTTPS only; no cookies; same-host redirects only (the door's rules).
/// - Never logs a request, URL, header or body, and never puts the key in an error.
/// - A 200 is not success: `create_expense` needs an empty `errors`, `delete_expense` needs `success == true`.
/// - 429 backs off: GETs retry once after a short bounded delay; POSTs are never retried (no duplicate expenses).
struct SplitwiseClient: SplitwiseAPI {
    static let baseURL = URL(string: "https://secure.splitwise.com/api/v3.0") ?? URL(fileURLWithPath: "/")
    static let defaultRetryAfter = 5
    static let maxRetryAfter = 30
    /// A GET waits at most this long before its single retry; a longer Retry-After is reported instead.
    static let maxAutoRetryDelay = 10

    let http: any HTTPPerforming
    let apiKey: SplitwiseAPIKey
    var timeout: TimeInterval = 30
    /// Injectable so tests don't actually wait.
    var sleep: @Sendable (TimeInterval) async -> Void = { seconds in
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    init(http: any HTTPPerforming, apiKey: SplitwiseAPIKey) {
        self.http = http
        self.apiKey = apiKey
    }

    // MARK: Endpoints

    func currentUser() async throws -> SplitwiseUser {
        struct Body: Decodable { let user: SplitwiseUser? }
        let data = try await send(path: "get_current_user", method: "GET", body: nil)
        guard let user = try decode(Body.self, from: data).user else { throw SplitwiseError.malformedResponse }
        return user
    }

    func groups() async throws -> [SplitwiseGroup] {
        struct Body: Decodable { let groups: [SplitwiseGroup]? }
        let data = try await send(path: "get_groups", method: "GET", body: nil)
        let all = try decode(Body.self, from: data).groups ?? []
        return all.filter { $0.id != SplitwiseGroup.nonGroupID }
    }

    func friends() async throws -> [SplitwisePerson] {
        struct Body: Decodable { let friends: [SplitwisePerson]? }
        let data = try await send(path: "get_friends", method: "GET", body: nil)
        return try decode(Body.self, from: data).friends ?? []
    }

    func categories() async throws -> [SplitwiseCategory] {
        struct Body: Decodable { let categories: [SplitwiseCategory]? }
        let data = try await send(path: "get_categories", method: "GET", body: nil)
        return try decode(Body.self, from: data).categories ?? []
    }

    func createExpense(_ request: SplitwiseCreateExpenseRequest) async throws -> SplitwiseCreatedExpense {
        struct Body: Decodable {
            let expenses: [SplitwiseCreatedExpense]?
            let errors: SplitwiseLooseJSON?
        }
        let data = try await send(path: "create_expense", method: "POST", body: try request.body())
        let body = try decode(Body.self, from: data)
        // "200 OK does not indicate a successful response. The operation was successful only if errors is empty."
        if let errors = body.errors, !errors.isEmpty { throw SplitwiseError.rejected(clean(errors.messages)) }
        guard let created = body.expenses?.first else { throw SplitwiseError.malformedResponse }
        return created
    }

    func deleteExpense(id: Int) async throws -> SplitwiseDeleteOutcome {
        struct Body: Decodable {
            let success: Bool?
            let errors: SplitwiseLooseJSON?
        }
        let data: Data
        do {
            data = try await send(path: "delete_expense/\(id)", method: "POST", body: nil)
        } catch SplitwiseError.notFound {
            // Nothing by that id any more: the goal (it's gone) is met.
            return .alreadyDeleted
        }
        let body = try decode(Body.self, from: data)
        if body.success == true { return .deleted }
        let messages = clean(body.errors?.messages ?? [])
        if Self.indicatesAlreadyDeleted(messages) { return .alreadyDeleted }
        throw SplitwiseError.rejected(messages)
    }

    /// `{"success": false, "errors": {"expense": ["does not exist, or has already been deleted"]}}`.
    static func indicatesAlreadyDeleted(_ messages: [String]) -> Bool {
        messages.contains {
            let lowered = $0.lowercased()
            return lowered.contains("already been deleted") || lowered.contains("does not exist")
        }
    }

    // MARK: Plumbing (internal for tests)

    func makeRequest(path: String, method: String, body: Data?) -> URLRequest {
        var request = URLRequest(url: Self.baseURL.appending(path: path))
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(apiKey.reveal())", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func send(path: String, method: String, body: Data?) async throws -> Data {
        var retried = false
        while true {
            do {
                let (data, response) = try await http.perform(makeRequest(path: path, method: method, body: body))
                return try interpret(status: response.statusCode, data: data, retryAfter: response.value(forHTTPHeaderField: "Retry-After"))
            } catch SplitwiseError.rateLimited(let seconds) where method == "GET" && !retried && seconds <= Self.maxAutoRetryDelay {
                retried = true
                await sleep(TimeInterval(seconds))
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as SplitwiseError {
                throw error
            } catch {
                throw SplitwiseError.network
            }
        }
    }

    /// Maps an HTTP status (and body) to data or a `SplitwiseError`. Pure, so it is tested without a network.
    func interpret(status: Int, data: Data, retryAfter: String?) throws -> Data {
        switch status {
        case 200..<300:
            return data
        case 400:
            let errors = (try? JSONDecoder().decode(ErrorsEnvelope.self, from: data))?.errors
            throw SplitwiseError.rejected(clean(errors?.messages ?? []))
        case 401:
            // `{ "error": "..." }`, singular. The text isn't shown: the fixed message says what to do.
            throw SplitwiseError.unauthorized
        case 403:
            throw SplitwiseError.forbidden
        case 404:
            throw SplitwiseError.notFound
        case 429:
            throw SplitwiseError.rateLimited(retryAfter: Self.retryAfterSeconds(retryAfter))
        default:
            throw SplitwiseError.badStatus(status)
        }
    }

    private struct ErrorsEnvelope: Decodable { let errors: SplitwiseLooseJSON? }

    /// `Retry-After` in whole seconds, bounded to 1...30; absent or an HTTP date -> the short default.
    static func retryAfterSeconds(_ header: String?) -> Int {
        guard let header, let seconds = Int(header.trimmingCharacters(in: .whitespaces)) else { return defaultRetryAfter }
        return min(max(seconds, 1), maxRetryAfter)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw SplitwiseError.malformedResponse }
    }

    /// Server text is shown to the user, so: no key (defensive), no control characters, bounded length.
    private func clean(_ messages: [String]) -> [String] {
        let secret = apiKey.reveal()
        return messages.prefix(6).map { message in
            var text = message.replacingOccurrences(of: secret, with: "•••")
            text = String(text.unicodeScalars.map { $0.value < 0x20 ? " " : Character($0) })
            return String(text.trimmingCharacters(in: .whitespaces).prefix(240))
        }
        .filter { !$0.isEmpty }
    }
}
