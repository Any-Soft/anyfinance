import Foundation

/// Claims a setup token: Base64-decode → `POST` the claim URL (empty body) → access URL.
///
/// - 200: body is the access URL (plain text). Must be `https://` with a user and password.
/// - 403: `ClaimError.rejected` (token missing or already claimed, so possibly compromised).
/// - anything else: `ClaimError.unexpectedResponse(status:)` (status code only; no body, no URL).
///
/// Pure: no Keychain, no UI. Never logs the token, claim URL, or access URL.
struct SimpleFINClaimClient: Sendable {
    let http: any HTTPPerforming

    func claim(setupToken: String) async throws -> SimpleFINAccessURL {
        let claimURL = try SetupToken.claimURL(from: setupToken)

        var request = URLRequest(url: claimURL)
        request.httpMethod = "POST"
        request.httpBody = Data()
        request.timeoutInterval = 30

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await http.perform(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ClaimError.network
        }

        switch response.statusCode {
        case 200:
            guard
                let body = String(data: data, encoding: .utf8),
                let accessURL = SimpleFINAccessURL(parsing: body)
            else { throw ClaimError.invalidAccessURL }
            return accessURL
        case 403:
            throw ClaimError.rejected
        default:
            throw ClaimError.unexpectedResponse(status: response.statusCode)
        }
    }
}
