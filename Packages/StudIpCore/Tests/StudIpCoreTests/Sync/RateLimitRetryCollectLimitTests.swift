//
// RateLimitRetryCollectLimitTests.swift
// StudIpCoreTests / Sync
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// `collectPages(limit:)` stops as soon as the limit is reached – exactly
// at it, without asking for the next page.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class RateLimitRetryCollectLimitTests: StudIpTestCase {
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    func test_collectPages_stopsExactlyAtTheLimit() async throws {
        MockURLProtocol.handler = { request in
            let url = request.url!
            let second = (url.query ?? "").contains("offset%5D=3") || (url.query ?? "").contains("offset]=3")
            let ids = second ? ["c-4", "c-5", "c-6"] : ["c-1", "c-2", "c-3"]
            let items = ids.map {
                #"{"type":"courses","id":"\#($0)","attributes":{"title":"T","course-number":"1","course-type":1}}"#
            }.joined(separator: ",")
            let next = second ? "null" : #""\#(Self.baseURL)courses?page%5Boffset%5D=3&page%5Blimit%5D=3""#
            let body = #"{"data":[\#(items)],"links":{"next":\#(next)}}"#
            return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(body.utf8))
        }
        let client = JsonApiClient(
            baseURL: Self.baseURL,
            tokenProvider: { "test-token" },
            session: MockURLProtocol.makeSession()
        )

        let courses = try await client.collectPages(CourseResource.self, at: "courses", pageSize: 3, limit: 3)

        XCTAssertEqual(courses.map(\.id), ["c-1", "c-2", "c-3"])
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1, "the limit was reached – no further page")
    }
}
