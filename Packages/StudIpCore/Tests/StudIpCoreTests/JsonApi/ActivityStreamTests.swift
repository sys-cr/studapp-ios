//
//  ActivityStreamTests.swift
//  StudIpCore / Tests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The activity stream: what a page decodes to, which entries are left out,
//  the request the client sends, how far it pages, and that every failure
//  answers `nil` instead of throwing into a background run.
//

@testable import StudIpCore
import XCTest

final class ActivityStreamTests: StudIpTestCase {
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private static let usersMeJson = #"{"data":{"type":"users","id":"u-self","attributes":{"username":"u"}}}"#
    private static let start = Date(timeIntervalSince1970: 1_760_900_000)
    private static let end = Date(timeIntervalSince1970: 1_761_000_000.9)

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    // MARK: - Decoding

    func test_decode_recordedPage_readsCourseTypeAndDate() throws {
        let page = try JsonApiClient.decodeActivityStream(
            from: self.fixture("activitystream-page"),
            excludingActor: "e7a0a84b161f3e8c09b4a0a2e8a58147"
        )

        XCTAssertEqual(page.activities, [
            Activity(
                id: "114",
                courseId: "a07535cf2f8a72df33c12ddfa4b53dde",
                activityType: "documents",
                mkdate: Date(timeIntervalSince1970: 1_792_620_194),
                actorId: "205f3efb7997a0fc9755da2b535038da"
            ),
            Activity(
                id: "115",
                courseId: "a07535cf2f8a72df33c12ddfa4b53dde",
                activityType: "courseware",
                mkdate: Date(timeIntervalSince1970: 1_792_620_194),
                actorId: "205f3efb7997a0fc9755da2b535038da"
            )
        ])
        XCTAssertNotNil(page.next)
    }

    func test_decode_mixedContexts_keepsOnlyCoursesAsCourse_andDropsOwnAndUndated() throws {
        let page = try JsonApiClient.decodeActivityStream(
            from: self.fixture("activitystream-mixed"),
            excludingActor: "u-self"
        )

        XCTAssertEqual(
            page.activities.map(\.id),
            ["201", "202", "204", "205"],
            "203 is the person's own, 206 has no date"
        )
        XCTAssertEqual(page.activities.map(\.courseId), ["c-analysis", "c-logic", nil, nil])
        XCTAssertEqual(page.activities.map(\.activityType), ["documents", "news", "message", "news"])
        XCTAssertEqual(page.activities.first?.mkdate, Date(timeIntervalSince1970: 1_792_480_500))
        XCTAssertEqual(page.activities.map(\.actorId), ["u-lecturer", "u-lecturer", "u-peer", "u-admin"])
        XCTAssertNil(page.next)
    }

    func test_decode_withoutOwnUserId_keepsOwnActions() throws {
        let page = try JsonApiClient.decodeActivityStream(
            from: self.fixture("activitystream-mixed"),
            excludingActor: nil
        )
        XCTAssertTrue(page.activities.contains { $0.id == "203" })
    }

    func test_decode_notACollection_throws() {
        XCTAssertThrowsError(try JsonApiClient.decodeActivityStream(
            from: Data(#"{"data":{"type":"activities","id":"1"}}"#.utf8),
            excludingActor: nil
        ))
        XCTAssertThrowsError(try JsonApiClient.decodeActivityStream(from: Data("<html>".utf8), excludingActor: nil))
    }

    // MARK: - Request

    func test_request_asksForTheWindowInWholeSeconds_onTheUsersRoute() async throws {
        let mixed = try self.fixture("activitystream-mixed")
        self.serve { url in url.path.hasSuffix("/users/me") ? (200, Data(Self.usersMeJson.utf8)) : (200, mixed) }

        let activities = await self.makeClient().activities(from: Self.start, to: Self.end)

        XCTAssertEqual(activities?.count, 4)
        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.last?.url)
        XCTAssertEqual(request.path, "/jsonapi.php/v1/users/u-self/activitystream")
        let query = Dictionary(
            uniqueKeysWithValues: (URLComponents(url: request, resolvingAgainstBaseURL: false)?.queryItems ?? [])
                .map { ($0.name, $0.value ?? "") }
        )
        XCTAssertEqual(query["filter[start]"], "1760900000")
        XCTAssertEqual(query["filter[end]"], "1761000000")
        XCTAssertEqual(query["page[limit]"], "50")
    }

    func test_paging_followsNext_butStopsAtTheCap() async {
        self.serve { url in
            if url.path.hasSuffix("/users/me") { return (200, Data(Self.usersMeJson.utf8)) }
            let offset = Int(URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "page[offset]" }?.value ?? "0") ?? 0
            return (200, Self.page(ids: ["a\(offset)", "b\(offset)"], nextOffset: offset + 2))
        }

        let activities = await self.makeClient().activities(from: Self.start, to: Self.end)

        XCTAssertEqual(activities?.count, 2 * JsonApiClient.activityStreamMaxPages)
        let streamRequests = MockURLProtocol.recordedRequests
            .filter { $0.url?.path.hasSuffix("/activitystream") == true }
        XCTAssertEqual(streamRequests.count, JsonApiClient.activityStreamMaxPages)
    }

    func test_emptyWindow_isEmpty() async {
        self.serve { url in url.path.hasSuffix("/users/me") ? (200, Data(Self.usersMeJson.utf8)) : (
            200,
            Self.page(ids: [])
        ) }
        let activities = await self.makeClient().activities(from: Self.start, to: Self.end)
        XCTAssertEqual(activities, [])
    }

    func test_endBeforeStart_asksNothing() async {
        let activities = await self.makeClient().activities(from: Self.end, to: Self.start)
        XCTAssertEqual(activities, [])
        XCTAssertTrue(MockURLProtocol.recordedRequests.isEmpty)
    }

    // MARK: - Fail-soft

    func test_missingRoute_answersNil() async {
        self.serve { url in
            url.path.hasSuffix("/users/me")
                ? (200, Data(Self.usersMeJson.utf8))
                : (404, Data(#"{"errors":[{"status":"404","title":"Not Found"}]}"#.utf8))
        }
        let activities = await self.makeClient().activities(from: Self.start, to: Self.end)
        XCTAssertNil(activities)
    }

    func test_unknownUser_answersNil_withoutAskingTheStream() async {
        self.serve { _ in (500, Data()) }
        let activities = await self.makeClient().activities(from: Self.start, to: Self.end)
        XCTAssertNil(activities)
        XCTAssertFalse(MockURLProtocol.recordedRequests.contains { $0.url?.path.hasSuffix("/activitystream") == true })
    }

    func test_brokenSecondPage_answersNil() async {
        self.serve { url in
            if url.path.hasSuffix("/users/me") { return (200, Data(Self.usersMeJson.utf8)) }
            let isFirst = url.query?.contains("offset") != true
            return (200, isFirst ? Self.page(ids: ["a"], nextOffset: 1) : Data("not json".utf8))
        }
        let activities = await self.makeClient().activities(from: Self.start, to: Self.end)
        XCTAssertNil(activities, "a partial result would move the baseline past what was never read")
    }

    // MARK: - Helpers

    private func serve(_ answer: @escaping @Sendable (URL) -> (Int, Data)) {
        MockURLProtocol.handler = { request in
            let url = request.url!
            let (status, body) = answer(url)
            return (MockURLProtocol.jsonApiResponse(url: url, status: status), body)
        }
    }

    private static func page(ids: [String], nextOffset: Int? = nil) -> Data {
        let entries = ids.map { id in
            #"{"type":"activities","id":"\#(id)","attributes":{"mkdate":"2026-10-20T09:15:00+02:00","activity-type":"wiki"},"#
                + #""relationships":{"context":{"data":{"type":"courses","id":"c-1"}}}}"#
        }
        let next = nextOffset.map {
            #","links":{"next":"/jsonapi.php/v1/users/u-self/activitystream?page%5Blimit%5D=50&page%5Boffset%5D=\#($0)"}"#
        } ?? ""
        return Data(#"{"data":[\#(entries.joined(separator: ","))]\#(next)}"#.utf8)
    }

    private func makeClient() -> JsonApiClient {
        JsonApiClient(baseURL: Self.baseURL, tokenProvider: { "test-token" }, session: MockURLProtocol.makeSession())
    }

    private func fixture(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw MissingFixture(name: name)
        }
        return try Data(contentsOf: url)
    }
}
