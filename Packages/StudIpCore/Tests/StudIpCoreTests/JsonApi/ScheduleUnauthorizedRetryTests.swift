//
//  ScheduleUnauthorizedRetryTests.swift
//  StudIpCore / Tests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The schedule endpoint carries its own 401 handling (it bypasses the
//  generic `performRequest` because of its heterogeneous payload). These
//  tests pin the retry bound: a server that answers 401 again after a
//  successful token refresh must surface the 401 instead of recursing –
//  every extra round would fire another token request.
//

@testable import StudIpCore
import XCTest

final class ScheduleUnauthorizedRetryTests: StudIpTestCase {
    private let baseURL = URL(string: "https://studip.example.org/jsonapi.php/v1/")!

    override func tearDown() {
        MockURLProtocol.handler = nil
        super.tearDown()
    }

    // MARK: - Schedule

    func test_fetchUserSchedule_retriesOnceAfterRefresh_thenThrows() async throws {
        let requestCount = LockedValue(0)
        let refreshCount = LockedValue(0)
        MockURLProtocol.handler = { request in
            requestCount.mutate { $0 += 1 }
            return (MockURLProtocol.jsonApiResponse(url: request.url!, status: 401), Data())
        }
        let client = JsonApiClient(
            baseURL: self.baseURL,
            tokenProvider: { "tok" },
            onUnauthorized: { refreshCount.mutate { $0 += 1 } },
            session: MockURLProtocol.makeSession()
        )

        do {
            _ = try await client.fetchUserSchedule(userId: "u-1")
            XCTFail("Expected the persistent 401 to surface")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 401)
        }
        XCTAssertEqual(requestCount.value, 2, "One original request plus exactly one retry")
        XCTAssertEqual(refreshCount.value, 1, "The token endpoint must be hit once, not per round")
    }

    func test_fetchUserSchedule_succeedsOnRetryAfterRefresh() async throws {
        let requestCount = LockedValue(0)
        let body = Data(#"{"data":[]}"#.utf8)
        MockURLProtocol.handler = { request in
            requestCount.mutate { $0 += 1 }
            if requestCount.value == 1 {
                return (MockURLProtocol.jsonApiResponse(url: request.url!, status: 401), Data())
            }
            return (MockURLProtocol.jsonApiResponse(url: request.url!), body)
        }
        let client = JsonApiClient(
            baseURL: self.baseURL,
            tokenProvider: { "tok" },
            onUnauthorized: {},
            session: MockURLProtocol.makeSession()
        )

        let response = try await client.fetchUserSchedule(userId: "u-1")
        XCTAssertTrue(response.personalEntries.isEmpty)
        XCTAssertEqual(requestCount.value, 2)
    }
}
