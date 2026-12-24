//
//  JsonApiClientSharedLookupTests.swift
//  StudIpCore / Tests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The actor suspends while a lookup is in flight; concurrent callers
//  share that one request instead of starting a request each, so a cold
//  start issues a single `/users/me` and a single membership fetch.
//

@testable import StudIpCore
import XCTest

final class JsonApiClientSharedLookupTests: StudIpTestCase {
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private static let usersMeJson = #"{"data":{"type":"users","id":"u-1","attributes":{"username":"u"}}}"#
    private static let membershipsJson = #"{"data":[{"type":"course-memberships","id":"c-1_u-1","attributes":{}}]}"#

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
        MockURLProtocol.handler = { request in
            let url = request.url!
            let body = url.path.hasSuffix("/users/me") ? Self.usersMeJson : Self.membershipsJson
            return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(body.utf8))
        }
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    func test_concurrentUserIdLookups_shareOneRequest() async throws {
        let client = self.makeClient()

        let ids = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0 ..< 8 {
                group.addTask { try await client.currentUserId() }
            }
            return try await group.reduce(into: [String]()) { $0.append($1) }
        }

        XCTAssertEqual(Set(ids), ["u-1"])
        XCTAssertEqual(Self.requestCount(suffix: "/users/me"), 1, "one roundtrip for eight callers")
    }

    func test_concurrentMembershipLookups_shareOneRequest() async throws {
        let client = self.makeClient()

        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0 ..< 5 {
                group.addTask { try await client.ownCourseMemberships().count }
            }
            for try await count in group {
                XCTAssertEqual(count, 1)
            }
        }

        XCTAssertEqual(Self.requestCount(suffix: "/course-memberships"), 1)
    }

    func test_membershipsAreReusedUntilTheyAgeOut() async throws {
        let clock = TestClock()
        let client = self.makeClient(now: { clock.value })

        _ = try await client.ownCourseMemberships()
        _ = try await client.ownCourseMemberships()
        XCTAssertEqual(Self.requestCount(suffix: "/course-memberships"), 1, "the second call is served from the copy")

        clock.advance(by: 901)
        _ = try await client.ownCourseMemberships()
        XCTAssertEqual(Self.requestCount(suffix: "/course-memberships"), 2, "a stale copy is replaced")
    }

    func test_forcedMembershipLookup_asksTheServer_andRenewsTheCopy() async throws {
        let client = self.makeClient()

        _ = try await client.ownCourseMemberships()
        _ = try await client.ownCourseMemberships(force: true)
        XCTAssertEqual(Self.requestCount(suffix: "/course-memberships"), 2)

        _ = try await client.ownCourseMemberships()
        XCTAssertEqual(Self.requestCount(suffix: "/course-memberships"), 2, "the renewed copy serves the next call")
    }

    private static func requestCount(suffix: String) -> Int {
        MockURLProtocol.recordedRequests.filter { ($0.url?.path ?? "").hasSuffix(suffix) }.count
    }

    private func makeClient(now: @Sendable @escaping () -> Date = { Date() }) -> JsonApiClient {
        JsonApiClient(
            baseURL: Self.baseURL,
            tokenProvider: { "test-token" },
            session: MockURLProtocol.makeSession(),
            now: now
        )
    }
}

/// Hand-wound clock: the membership copy ages out after a fixed interval and
/// a test must not wait for it.
private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_700_000_000)

    var value: Date {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.date
    }

    func advance(by seconds: TimeInterval) {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.date += seconds
    }
}

// MARK: - Paging suffix in the request log

extension JsonApiClientSharedLookupTests {
    /// The log line has to tell a long walk apart from one that never ends.
    func test_pagingSuffix_showsOffsetAndLimit() throws {
        let paged =
            try XCTUnwrap(
                URL(string: "https://hs.example/v1/courses/c-1/file-refs?page%5Blimit%5D=200&page%5Boffset%5D=400")
            )
        let plainBrackets = try XCTUnwrap(URL(string: "https://hs.example/v1/x?page[limit]=30"))
        let unpaged = try XCTUnwrap(URL(string: "https://hs.example/v1/users/me"))
        let filtered =
            try XCTUnwrap(URL(string: "https://hs.example/v1/x?filter%5Bupdated_since%5D=2026-09-20T10:00:00Z"))

        XCTAssertEqual(JsonApiClient.pagingSuffixForTesting(paged), " page=400+200")
        XCTAssertEqual(JsonApiClient.pagingSuffixForTesting(plainBrackets), " page=0+30")
        XCTAssertEqual(JsonApiClient.pagingSuffixForTesting(unpaged), "")
        XCTAssertEqual(
            JsonApiClient.pagingSuffixForTesting(filtered), "",
            "a filter value must never reach the log"
        )
    }
}
