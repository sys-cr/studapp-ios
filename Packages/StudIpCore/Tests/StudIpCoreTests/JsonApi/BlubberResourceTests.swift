// BlubberResourceTests.swift
// StudIpCoreTests / JsonApi
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Decoder tests for the Blubber resources against real Stud.IP 6.2
// responses (Fixtures/blubber-*.json): thread list with sparse fieldsets,
// a comment tail with included authors, and the server's rejection of an
// unsupported sort field.

@testable import StudIpCore
import XCTest

final class BlubberResourceTests: StudIpTestCase {
    private let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private let threadId = "568344f541a946665eb5981c8c408040"

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - Threads

    func test_decodes_threadCollection_withContextAndUnseenMeta() async throws {
        try self.serve("blubber-threads-collection")
        let doc = try await self.client().fetch(BlubberThreadResource.self, at: "blubber-threads")
        let threads = doc.data.items
        XCTAssertEqual(threads.count, 5)

        let course = try XCTUnwrap(threads.first)
        XCTAssertEqual(course.id, self.threadId)
        XCTAssertEqual(course.contextType, "course")
        XCTAssertEqual(course.contextId, "6c6174c31417e00b220686d458f3001c")
        XCTAssertEqual(course.authorId, "592dd5d9b0b7840e3d227273f2696cda")
        XCTAssertEqual(course.unseenComments, 6)
        XCTAssertTrue(course.isCommentable)
        XCTAssertFalse(course.isWritable)
        XCTAssertTrue(course.isFollowed)
        XCTAssertEqual(course.latestActivity, Date(timeIntervalSince1970: 1_789_740_067))
        XCTAssertTrue(course.name.hasPrefix("Mediävistik II"))

        let publicThread = try XCTUnwrap(threads.first { $0.contextType == "public" })
        XCTAssertNil(publicThread.contextId)
    }

    func test_thread_mapsToDomain_withSanitizedBodyAndLocalReadMarker() async throws {
        try self.serve("blubber-threads-collection")
        let doc = try await self.client().fetch(BlubberThreadResource.self, at: "blubber-threads")
        let resource = try XCTUnwrap(doc.data.items.first)
        let thread = BlubberThread.from(resource, orgId: "demo", localVisitedAt: nil)
        XCTAssertEqual(thread.orgId, "demo")
        XCTAssertEqual(thread.contextType, .course)
        XCTAssertEqual(thread.contextId, "6c6174c31417e00b220686d458f3001c")
        XCTAssertEqual(thread.serverUnseenCount, 6)
        XCTAssertNil(thread.localVisitedAt)
        XCTAssertEqual(thread.bodyHtml, "Übungsblatt 3, Aufgabe 2: Bin ich der Einzige, der bei (b) hängt?")
    }

    func test_thread_treatsEpochLatestActivityAsNone() async throws {
        // Stud.IP renders `date('c', null)` for a channel without comments.
        let json = #"""
        {"data":{"type":"blubber-threads","id":"t1","attributes":{
          "name":"Leer","context-type":"course","content-html":null,
          "is-commentable":true,"is-writable":false,"is-followed":false,
          "latest-activity":"1970-01-01T01:00:00+01:00","visited-at":"2026-06-21T00:00:00+02:00",
          "mkdate":"2026-09-19T10:35:44+02:00","chdate":"2026-09-19T10:35:44+02:00"}}}
        """#
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!), Data(json.utf8)) }
        let doc = try await self.client().fetch(BlubberThreadResource.self, at: "blubber-threads/t1")
        guard case let .single(resource) = doc.data else { return XCTFail("Expected single payload") }
        let thread = BlubberThread.from(resource, orgId: "demo", localVisitedAt: nil)
        XCTAssertNil(thread.latestActivity)
        XCTAssertNil(thread.bodyHtml)
        XCTAssertEqual(thread.name, "Leer")
    }

    // MARK: - Comments

    func test_decodes_commentTail_withIncludedAuthors() async throws {
        try self.serve("blubber-comments-tail")
        let client = self.client()
        let result = try await client.fetchAllPages(
            BlubberCommentResource.self,
            at: "blubber-threads/\(self.threadId)/comments",
            includes: ["author"],
            pageSize: 50
        )
        XCTAssertEqual(result.resources.count, 6)
        let newest = try XCTUnwrap(result.resources.first)
        XCTAssertEqual(newest.id, "8598ecec15d218ac1fe2fa5d17b32cfb")
        XCTAssertEqual(newest.authorId, "5b2b1b6b2f5e399ea93dc7136a86e835")
        XCTAssertEqual(newest.threadId, self.threadId)
        XCTAssertFalse(newest.isWritable)
        XCTAssertEqual(newest.mkdate, Date(timeIntervalSince1970: 1_789_740_067))
        XCTAssertEqual(newest.content, "Bei mir läuft's so – vielleicht hilft euch das auch.")

        let names = BlubberComment.authorNames(from: result.included)
        XCTAssertEqual(names[newest.authorId ?? ""], "Alfred Mitschke")
        let comment = BlubberComment.from(newest, orgId: "demo", threadId: self.threadId, authorNames: names)
        XCTAssertEqual(comment.authorName, "Alfred Mitschke")
        XCTAssertEqual(comment.bodyPlain, "Bei mir läuft's so – vielleicht hilft euch das auch.")
        XCTAssertFalse(comment.bodyHtml.contains("formatted-content"))
        XCTAssertEqual(comment.contentRaw, newest.content)
    }

    func test_sortRejection_surfacesAsBadRequest() async throws {
        let body = try self.fixture("blubber-comments-sort-400")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 400), body)
        }
        do {
            _ = try await self.client().fetch(
                BlubberCommentResource.self,
                at: "blubber-threads/x/comments",
                sort: "-chdate"
            )
            XCTFail("Expected a JsonApiError")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 400)
            XCTAssertTrue(BlubberCommentResource.isSortRejection(error))
        }
    }

    // MARK: - Query building

    func test_buildURL_appendsSortAndSparseFieldsets() throws {
        let url = try JsonApiClient.buildURL(
            base: self.baseURL,
            path: "blubber-threads/x/comments",
            filters: ["before": "2026-09-18T16:01:07+02:00"],
            includes: ["author"],
            pageSize: 50,
            sort: "-mkdate",
            fields: ["users": ["formatted-name", "avatar"], "blubber-comments": ["content", "mkdate"]]
        )
        let query = try XCTUnwrap(url.query?.removingPercentEncoding)
        XCTAssertTrue(query.contains("sort=-mkdate"))
        XCTAssertTrue(query.contains("fields[blubber-comments]=content,mkdate"))
        XCTAssertTrue(query.contains("fields[users]=formatted-name,avatar"))
        XCTAssertTrue(query.contains("filter[before]=2026-09-18T16:01:07+02:00"))
        XCTAssertTrue(query.contains("page[limit]=50"))
        XCTAssertFalse(
            url.absoluteString.contains("+02:00"),
            "plus must be percent-encoded, Stud.IP reads a raw + as a space"
        )
    }

    // MARK: - Helpers

    private func client() -> JsonApiClient {
        JsonApiClient(baseURL: self.baseURL, tokenProvider: { "tok" }, session: MockURLProtocol.makeSession())
    }

    private func serve(_ fixtureName: String) throws {
        let body = try self.fixture(fixtureName)
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!), body) }
    }

    private func fixture(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            // A missing fixture is a broken test, not a reason to skip it: a skip
            // keeps the run green while the case it covers is never exercised.
            throw MissingFixture(name: name)
        }
        return try Data(contentsOf: url)
    }
}
