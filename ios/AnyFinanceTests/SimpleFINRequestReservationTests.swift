import Foundation
import XCTest
@testable import AnyFinance

/// Overlapping `/accounts` calls must not pass the rolling cap together. Calls are held inside the fake
/// HTTP layer until the test answers them, so the overlap never depends on timing. Every wait has a limit that
/// only a broken run reaches; reaching it lets all held and later calls go, then fails the test.
final class SimpleFINRequestReservationTests: XCTestCase {
    private let t0 = TestData.t0

    func testOverlappingCallIsRefusedWhileTheLastSlotIsInFlight() async throws {
        let http = HeldHTTP(holding: 1)
        let storage = InMemoryRequestLogStorage()
        let limiter = RequestRateLimiter(storage: storage, limit: 1)
        let first = Task { try await callAccounts(http, limiter) }
        try await http.waitUntilHeld()

        // A second client shares the same limiter.
        await assertThrows(.rateLimited(nextAllowed: t0.addingTimeInterval(24 * 3600))) {
            try await fetch(http, limiter)
        }
        let inFlight = await limiter.status(at: t0)
        XCTAssertEqual(inFlight.used, 1)
        XCTAssertEqual(try storage.load(), [], "nothing is recorded until the call ends")

        await http.answerHeld(with: .success(200))
        try await finish(first, http)
        let calls = await http.callCount
        let after = await limiter.status(at: t0)
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(after.used, 1, "the reservation becomes one record, not two")
        XCTAssertEqual(try storage.load(), [t0])
    }

    func testABurstNeverExceedsTheCap() async throws {
        let http = HeldHTTP(holding: 24)
        let limiter = RequestRateLimiter(storage: InMemoryRequestLogStorage())

        let overCap = XCTestExpectation(description: "the six calls over the cap finish")
        overCap.expectedFulfillmentCount = 6
        let burst = (0..<30).map { _ in
            Task {
                defer { overCap.fulfill() }
                try await callAccounts(http, limiter)
            }
        }
        // 24 calls are held, so the first six to finish are the ones over the cap.
        try await http.waitUntilHeld()
        try await http.wait(for: overCap)
        await http.answerHeld(with: .success(200))

        var refused = 0
        for call in burst {
            do {
                try await finish(call, http)
            } catch SimpleFINFetchError.rateLimited {
                refused += 1
            }
        }

        XCTAssertEqual(refused, 6)
        let calls = await http.callCount
        let status = await limiter.status(at: t0)
        XCTAssertEqual(calls, 24)
        XCTAssertEqual(status.used, 24)
    }

    func testFailuresThatDoNotCountGiveTheSlotBack() async throws {
        let failures: [any Error & Sendable] = [
            URLError(.notConnectedToInternet), URLError(.cancelled), CancellationError(), FixtureError.invalid,
        ]
        for failure in failures {
            let http = HeldHTTP(holding: 1)
            let storage = InMemoryRequestLogStorage()
            let limiter = RequestRateLimiter(storage: storage, limit: 1)
            let first = Task { try await callAccounts(http, limiter) }
            try await http.waitUntilHeld()
            await assertThrows(.rateLimited(nextAllowed: t0.addingTimeInterval(24 * 3600))) {
                try await fetch(http, limiter)
            }

            await http.answerHeld(with: .failure(failure))
            do {
                try await finish(first, http)
                XCTFail("expected \(failure) to end the call")
            } catch {
                if failure is CancellationError {
                    XCTAssertTrue(error is CancellationError)
                } else {
                    XCTAssertEqual(error as? SimpleFINFetchError, .network(mayHaveReachedServer: false))
                }
            }
            let status = await limiter.status(at: t0)
            XCTAssertEqual(status.used, 0, "\(failure)")
            XCTAssertEqual(try storage.load(), [])

            // The freed slot is usable.
            try await fetch(http, limiter)
            let calls = await http.callCount
            XCTAssertEqual(calls, 2)
        }
    }

    func testFailuresThatMayHaveReachedTheServerKeepTheSlot() async throws {
        let http = HeldHTTP(holding: 1)
        let limiter = RequestRateLimiter(storage: InMemoryRequestLogStorage(), limit: 1)
        let first = Task { try await callAccounts(http, limiter) }
        try await http.waitUntilHeld()
        await http.answerHeld(with: .failure(URLError(.timedOut)))

        await assertThrows(.network(mayHaveReachedServer: true)) { try await finish(first, http) }
        await assertThrows(.rateLimited(nextAllowed: t0.addingTimeInterval(24 * 3600))) {
            try await fetch(http, limiter)
        }
        let calls = await http.callCount
        XCTAssertEqual(calls, 1)
    }

    func testReservationsCountAfterRecordedRequestsForTheNextSlot() async {
        let limiter = RequestRateLimiter(storage: InMemoryRequestLogStorage(), limit: 2)
        await limiter.recordRequest(at: t0)
        let now = t0.addingTimeInterval(60)
        let granted = await limiter.reserveRequest(at: now)
        XCTAssertNil(granted)
        let refusal = await limiter.reserveRequest(at: now)
        XCTAssertEqual(refusal?.used, 2)
        XCTAssertEqual(refusal?.nextAllowed, t0.addingTimeInterval(24 * 3600), "the oldest request frees first")
    }

    // MARK: Helpers

    private func assertThrows(
        _ expected: SimpleFINFetchError, line: UInt = #line, _ body: () async throws -> Void
    ) async {
        do {
            try await body()
            XCTFail("expected \(expected)", line: line)
        } catch {
            XCTAssertEqual(error as? SimpleFINFetchError, expected, line: line)
        }
    }
}

private struct WaitTimedOut: Error { let waitingFor: String }

/// One call through its own client, so only the limiter is shared. It has no time limit of its own.
private func callAccounts(_ http: HeldHTTP, _ limiter: RequestRateLimiter) async throws {
    let now = TestData.t0
    let client = SimpleFINClient(http: http, limiter: limiter, now: { now })
    _ = try await client.fetchAccounts(accessURL: TestData.accessURL(), startDate: now, endDate: now)
}

/// Starts a call and waits for it to finish.
private func fetch(_ http: HeldHTTP, _ limiter: RequestRateLimiter) async throws {
    try await finish(Task { try await callAccounts(http, limiter) }, http)
}

/// The call's result, or `WaitTimedOut`. Awaiting `call.value` directly could wait forever.
private func finish(_ call: Task<Void, any Error>, _ http: HeldHTTP) async throws {
    let finished = XCTestExpectation(description: "the call finishes")
    Task {
        _ = await call.result
        finished.fulfill()
    }
    try await http.wait(for: finished)
    try await call.value
}

/// Holds the first `holding` calls until the test answers them; later calls get an immediate 200.
private actor HeldHTTP: HTTPPerforming {
    private let holding: Int
    private let allHeld: XCTestExpectation
    private var held: [CheckedContinuation<Int, any Error>] = []
    /// Once set, a call that would have been held gets this straight away, however late it arrives.
    private var answer: Result<Int, any Error>?
    private(set) var callCount = 0

    init(holding: Int) {
        self.holding = holding
        allHeld = XCTestExpectation(description: "\(holding) calls are held")
        allHeld.expectedFulfillmentCount = holding
    }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        callCount += 1
        var status = 200
        if callCount <= holding {
            if let answer {
                status = try answer.get()
            } else {
                status = try await withCheckedThrowingContinuation { continuation in
                    held.append(continuation)
                    allHeld.fulfill()
                }
            }
        }
        guard
            let url = request.url,
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)
        else { throw URLError(.badServerResponse) }
        return (Data(#"{"errors":[],"accounts":[]}"#.utf8), response)
    }

    func waitUntilHeld() async throws { try await wait(for: allHeld) }

    /// On timeout, lets every held and later call go, so nothing stays suspended after the test fails.
    func wait(for expectation: XCTestExpectation) async throws {
        guard await XCTWaiter.fulfillment(of: [expectation], timeout: 10) == .completed else {
            let error = WaitTimedOut(waitingFor: expectation.expectationDescription)
            answerHeld(with: .failure(error))
            throw error
        }
    }

    func answerHeld(with result: Result<Int, any Error>) {
        answer = result
        let continuations = held
        held = []
        continuations.forEach { $0.resume(with: result) }
    }
}
