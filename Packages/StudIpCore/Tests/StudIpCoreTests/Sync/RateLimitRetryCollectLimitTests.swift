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

    /// A long page keeps the caller busy long enough for a producer that runs
    /// ahead to send the next request before the limit is reached. Whether it
    /// does is a matter of scheduling, hence the rounds.
    func test_collectPages_longPages_neverAskForAFurtherPage() async throws {
        let pageSize = 1_000
        let rounds = 40
        Self.serveEndlessPages(of: pageSize)
        let client = Self.makeClient()

        for _ in 0 ..< rounds {
            let courses = try await client.collectPages(
                CourseResource.self, at: "courses", pageSize: pageSize, limit: pageSize
            )
            XCTAssertEqual(courses.map(\.id), (0 ..< pageSize).map { "c-\($0)" })
        }

        XCTAssertEqual(MockURLProtocol.recordedRequests.count, rounds, "one page per collection is enough")
    }

    func test_collectPages_limitInsideSecondPage_keepsTheOrderAndCutsThere() async throws {
        Self.serveEndlessPages(of: 3)
        let client = Self.makeClient()

        let courses = try await client.collectPages(CourseResource.self, at: "courses", pageSize: 3, limit: 5)

        XCTAssertEqual(courses.map(\.id), ["c-0", "c-1", "c-2", "c-3", "c-4"])
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 2)
    }

    func test_collectPages_withLimit_retriesARateLimitedPage() async throws {
        Self.serveEndlessPages(of: 3)
        let pages = try XCTUnwrap(MockURLProtocol.handler)
        MockURLProtocol.handler = { request in
            guard MockURLProtocol.recordedRequests.count > 1 else {
                return try TransportFault.hugeRetryAfter429.reply(to: request)
            }
            return try pages(request)
        }
        let client = Self.makeClient()

        let courses = try await client.collectPages(
            CourseResource.self, at: "courses", pageSize: 3, limit: 3, retry: RateLimitRetry(sleep: { _ in })
        )

        XCTAssertEqual(courses.map(\.id), ["c-0", "c-1", "c-2"])
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 2)
    }

    /// The course search cancels a running query on every further keystroke
    /// and shows an error for everything that throws.
    func test_collectPages_withLimit_cancelledDuringARequest_endsWithoutAnError() async throws {
        Self.serveEndlessPages(of: 3)
        let pages = try XCTUnwrap(MockURLProtocol.handler)
        let requested = self.expectation(description: "request sent")
        MockURLProtocol.handler = { request in
            requested.fulfill()
            Thread.sleep(forTimeInterval: 0.3)
            return try pages(request)
        }
        let client = Self.makeClient()

        let collection = Task {
            try await client.collectPages(CourseResource.self, at: "courses", pageSize: 3, limit: 3)
        }
        await self.fulfillment(of: [requested], timeout: 10)
        collection.cancel()

        let courses = try await collection.value
        XCTAssertEqual(courses.map(\.id), [])
    }

    private static func makeClient() -> JsonApiClient {
        JsonApiClient(
            baseURL: self.baseURL,
            tokenProvider: { "test-token" },
            session: MockURLProtocol.makeSession()
        )
    }

    /// Serves `c-0`, `c-1`, … in pages of `size`; every page links to a next one.
    private static func serveEndlessPages(of size: Int) {
        MockURLProtocol.handler = { request in
            let url = request.url!
            let offset = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "page[offset]" }?.value.flatMap(Int.init) ?? 0
            let items = (offset ..< offset + size).map {
                #"{"type":"courses","id":"c-\#($0)","attributes":{"title":"T","course-number":"1","course-type":1}}"#
            }.joined(separator: ",")
            let next = "\(Self.baseURL)courses?page%5Boffset%5D=\(offset + size)&page%5Blimit%5D=\(size)"
            let body = #"{"data":[\#(items)],"links":{"next":"\#(next)"}}"#
            return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(body.utf8))
        }
    }
}
