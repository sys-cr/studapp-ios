//
// RateLimitRetryTests.swift
// StudIpCoreTests / Sync
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore
import XCTest

final class RateLimitRetryTests: StudIpTestCase {
    /// Records requested delays instead of sleeping.
    private actor SleepLog {
        var delays: [Duration] = []
        func record(_ delay: Duration) {
            self.delays.append(delay)
        }
    }

    private actor Counter {
        var value = 0
        func next() -> Int {
            self.value += 1
            return self.value
        }
    }

    private func policy(_ log: SleepLog, attempts: Int = 3) -> RateLimitRetry {
        RateLimitRetry(maxAttempts: attempts, baseDelay: .seconds(2)) { await log.record($0) }
    }

    func test_succeedsAfterRateLimitWithExponentialBackoff() async throws {
        let log = SleepLog()
        let calls = Counter()
        let result = try await self.policy(log).run {
            if await calls.next() < 3 { throw JsonApiError(status: 429) }
            return "ok"
        }
        XCTAssertEqual(result, "ok")
        let delays = await log.delays
        XCTAssertEqual(delays, [.seconds(2), .seconds(4)])
    }

    func test_givesUpAfterMaxAttemptsAndRethrowsTheRateLimit() async {
        let log = SleepLog()
        let calls = Counter()
        do {
            _ = try await self.policy(log).run { () -> Int in
                _ = await calls.next()
                throw JsonApiError(status: 429)
            }
            XCTFail("Expected the last 429 to be rethrown")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 429)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
        let count = await calls.value
        XCTAssertEqual(count, 3)
    }

    func test_honoursRetryAfterInsteadOfBackoff() async throws {
        let log = SleepLog()
        let calls = Counter()
        let result = try await self.policy(log).run {
            if await calls.next() < 2 { throw JsonApiError(status: 429, retryAfter: 7) }
            return "ok"
        }
        XCTAssertEqual(result, "ok")
        let delays = await log.delays
        XCTAssertEqual(delays, [.seconds(7)])
    }

    func test_capsRetryAfterAtSixtySeconds() {
        let delay = RateLimitRetry.standard.delay(for: JsonApiError(status: 429, retryAfter: 3_600), attempt: 1)
        XCTAssertEqual(delay, .seconds(60))
    }

    func test_hugeRetryAfterIsCappedWithoutTrapping() {
        // Int64(retryAfter * 1000) would trap above ~9.2e15 without the cap.
        let delay = RateLimitRetry.standard.delay(
            for: JsonApiError(status: 429, retryAfter: 10_000_000_000_000_000),
            attempt: 1
        )
        XCTAssertEqual(delay, .seconds(60))
    }

    func test_parsesRetryAfterSecondsAndHttpDate() {
        XCTAssertEqual(JsonApiClient.parseRetryAfter("30"), 30)
        XCTAssertEqual(JsonApiClient.parseRetryAfter(" 5 "), 5)
        XCTAssertNil(JsonApiClient.parseRetryAfter(nil))
        XCTAssertNil(JsonApiClient.parseRetryAfter("soon"))
        let now = Date(timeIntervalSince1970: 1_445_412_450) // Wed, 21 Oct 2015 07:27:30 GMT
        XCTAssertEqual(JsonApiClient.parseRetryAfter("Wed, 21 Oct 2015 07:28:00 GMT", now: now), 30)
        XCTAssertEqual(JsonApiClient.parseRetryAfter("Wed, 21 Oct 2015 07:00:00 GMT", now: now), 0)
    }

    /// `Retry-After: Int.max` parsed fine but became a Double just above
    /// `Int.max`, and printing the error – every sync logs it – trapped.
    func test_hugeRetryAfter_isCappedAndPrintable() {
        XCTAssertEqual(JsonApiClient.parseRetryAfter("9223372036854775807"), JsonApiClient.maxRetryAfterSeconds)
        XCTAssertEqual(
            JsonApiClient.parseRetryAfter("Fri, 31 Dec 9999 23:59:59 GMT", now: Date(timeIntervalSince1970: 0)),
            JsonApiClient.maxRetryAfterSeconds
        )
        let error = JsonApiError(status: 429, code: nil, title: nil, detail: nil, source: nil, retryAfter: 1e300)
        XCTAssertTrue(error.description.contains("retryAfter=∞"))
    }

    func test_otherErrorsAreNotRetried() async {
        let log = SleepLog()
        let calls = Counter()
        do {
            _ = try await self.policy(log).run { () -> Int in
                _ = await calls.next()
                throw JsonApiError(status: 500)
            }
            XCTFail("Expected the 500 to be rethrown")
        } catch {}
        let count = await calls.value
        XCTAssertEqual(count, 1)
        let delays = await log.delays
        XCTAssertTrue(delays.isEmpty)
    }
}
