//
//  IncompletePagingTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A server that names a next page the client must not fetch. The pages so
//  far must not pass for the whole collection, or everything behind them
//  would be pruned from the cache.
//

@testable import StudIpCore
import XCTest

final class IncompletePagingTests: StudIpTestCase {
    private static let orgId = "dev"

    /// Another host, without TLS, and the same page again.
    private static let refusedLinks = [
        "https://elsewhere.example.org/jsonapi.php/v1/courses",
        "http://hs.example/jsonapi.php/v1/courses?page%5Boffset%5D=30",
        "/jsonapi.php/v1/courses?page%5Blimit%5D=30"
    ]

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    private static func client() -> JsonApiClient {
        JsonApiClient(
            baseURL: URL(string: "https://hs.example/jsonapi.php/v1/")!,
            tokenProvider: { "tok" },
            session: MockURLProtocol.makeSession()
        )
    }

    private static let course =
        #"{"type":"courses","id":"c-1","attributes":{"title":"T","course-number":"1","course-type":1}}"#

    /// One page with `item` that links to `next`; `users/me` for the services.
    private func serve(_ item: String, at path: String, next: String) {
        MockURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let json = if url.path.hasSuffix("/users/me") {
                #"{"data":{"type":"users","id":"u-1","attributes":{"username":"me"}}}"#
            } else if url.path.hasSuffix(path) {
                #"{"data":[\#(item)],"links":{"next":"\#(next)"}}"#
            } else {
                #"{"data":[]}"#
            }
            return (MockURLProtocol.jsonApiResponse(url: url), Data(json.utf8))
        }
    }

    private func assertIncomplete(_ message: String, _ body: () async throws -> some Any) async {
        do {
            _ = try await body()
            XCTFail("must not count as complete: \(message)")
        } catch {
            XCTAssertEqual(error as? JsonApiError, .incompletePaging, message)
        }
    }

    // MARK: - Client

    func test_wholeCollection_isNeverPartial() async {
        for next in Self.refusedLinks {
            self.serve(Self.course, at: "/courses", next: next)
            await self.assertIncomplete("collectPages \(next)") {
                try await Self.client().collectPages(CourseResource.self, at: "courses")
            }
            await self.assertIncomplete("fetchAllPages \(next)") {
                try await Self.client().fetchAllPages(CourseResource.self, at: "courses").resources
            }
        }
        XCTAssertTrue(MockURLProtocol.recordedRequests.allSatisfy { $0.url?.path == "/jsonapi.php/v1/courses" })
    }

    func test_displayCallers_getWhatArrived() async throws {
        self.serve(Self.course, at: "/courses", next: Self.refusedLinks[0])
        let client = Self.client()

        let limited = try await client.collectPages(CourseResource.self, at: "courses", limit: 30)
        let collected = try await client.collectPages(CourseResource.self, at: "courses", allowsPartial: true)
        let fetched = try await client.fetchAllPages(CourseResource.self, at: "courses", allowsPartial: true)

        XCTAssertEqual(limited.map(\.id), ["c-1"])
        XCTAssertEqual(collected.map(\.id), ["c-1"])
        XCTAssertEqual(fetched.resources.map(\.id), ["c-1"])
    }

    /// Every page names a new one: the walk stops at the cap.
    func test_endlessCollection_isIncomplete() async {
        let counter = LockedValue(0)
        MockURLProtocol.handler = { request in
            counter.mutate { $0 += 1 }
            let json = #"{"data":[],"links":{"next":"/jsonapi.php/v1/courses?page%5Boffset%5D=\#(counter.value)"}}"#
            return try (MockURLProtocol.jsonApiResponse(url: XCTUnwrap(request.url)), Data(json.utf8))
        }
        await self.assertIncomplete("endless") {
            try await Self.client().collectPages(CourseResource.self, at: "courses")
        }
        XCTAssertEqual(counter.value, PaginationGuard.maxPages)
    }

    func test_endlessCalendar_isIncomplete() async {
        let event = EventSyncUserEventsTests.personalEvent(id: "p-1")
        MockURLProtocol.handler = { request in
            let json = #"{"data":[\#(event)],"meta":{"page":{"offset":0,"limit":100,"total":999999}}}"#
            return try (MockURLProtocol.jsonApiResponse(url: XCTUnwrap(request.url)), Data(json.utf8))
        }
        await self.assertIncomplete("calendar") { try await Self.client().userEvents(windowStart: Date()) }
    }

    func test_coursewareTree_isMarkedAsCut() async throws {
        self.serve(
            #"{"type":"courseware-structural-elements","id":"2","attributes":{"title":"T","position":0}}"#,
            at: "/descendants", next: Self.refusedLinks[0]
        )
        let result = try await Self.client().coursewareDescendants(rootId: "1", etag: nil)
        guard case let .fresh(_, isTruncated, etag) = result else { return XCTFail("\(result)") }
        XCTAssertTrue(isTruncated)
        XCTAssertNil(etag)
    }

    /// The list goes into a CSV file.
    func test_courseMembers_areAllOrAnError() async {
        self.serve(
            #"{"type":"course-memberships","id":"c-1_u-1","attributes":{"permission":"autor"}}"#,
            at: "/memberships", next: Self.refusedLinks[0]
        )
        let repository = JsonApiLecturerCommunicationRepository(clientProvider: { _ in Self.client() })
        do {
            let members = try await repository.courseMembers(courseId: "c-1", orgId: Self.orgId)
            XCTFail("\(members.count) people passed as all")
        } catch {
            XCTAssertTrue(error is LecturerCommunicationError, "\(error)")
        }
    }

    // MARK: - Callers that prune

    func test_channelList_keepsWhatItDidNotSee() async throws {
        let threads = InMemoryBlubberThreadRepository()
        try await threads.upsertAll([BlubberThread(
            id: "cached", orgId: Self.orgId, contextType: .private, contextId: nil, name: "Chat", bodyHtml: nil,
            isCommentable: true, isWritable: true, isFollowed: true, latestActivity: nil, mkdate: Date(),
            chdate: Date(), serverUnseenCount: nil, localVisitedAt: nil
        )])
        self.serve(
            #"{"type":"blubber-threads","id":"new","attributes":{"mkdate":"2026-09-20T09:00:00Z","chdate":"2026-09-20T09:00:00Z"}}"#,
            at: "/blubber-threads", next: Self.refusedLinks[0]
        )
        let service = BlubberSyncService(
            clientProvider: { _ in Self.client() },
            threadRepository: threads,
            commentRepository: InMemoryBlubberCommentRepository()
        )

        let outcome = await service.syncList(orgId: Self.orgId, full: true)

        XCTAssertEqual(outcome, .failed(status: -1))
        let stored = try await threads.all(forOrgId: Self.orgId)
        XCTAssertEqual(stored.map(\.id), ["cached"])
    }

    /// New mail of the first page arrives, and nothing is deleted.
    func test_mailbox_storesWhatArrived_andPrunesNothing() async throws {
        let messages = FaultMessageRepository()
        try await messages.upsert(Message(
            id: "cached", orgId: Self.orgId, subject: "Alt", bodyHtml: "", bodyPlain: "",
            isRead: true, mkdate: .distantPast, chdate: .distantPast
        ))
        self.serve(
            #"{"type":"messages","id":"new","attributes":{"subject":"Neu","message":"","is-read":false,"#
                + #""mkdate":"2026-09-20T09:00:00Z","chdate":"2026-09-20T09:00:00Z"}}"#,
            at: "/inbox", next: Self.refusedLinks[0]
        )
        let service = MessageSyncService(clientProvider: { _ in Self.client() }, repository: messages)

        let result = await service.syncAggregated(orgId: Self.orgId)

        XCTAssertFalse(result.failed)
        let stored = try await messages.all(forOrgId: Self.orgId)
        XCTAssertEqual(Set(stored.map(\.id)), ["cached", "new"])
    }
}
