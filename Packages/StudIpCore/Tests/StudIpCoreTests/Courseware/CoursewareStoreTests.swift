//
//  CoursewareStoreTests.swift
//  StudIpCoreTests / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Requests and session memory: the exact routes, the conditional tree
//  request, which failures fall back to the session's copy and which never
//  do, eviction on 403/404, the response cap and the sign-out epoch.
//

import Foundation
@testable import StudIpCore
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

final class CoursewareStoreTests: StudIpTestCase {
    private let etag = "W/\"12f5033fbba8d295d27d61171f5d9110\""

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func client(refreshes: LockedValue<Int>? = nil) -> JsonApiClient {
        JsonApiClient(
            baseURL: CoursewareFixtures.baseURL,
            tokenProvider: { "tok" },
            onUnauthorized: refreshes.map { counter in { counter.mutate { $0 += 1 } } },
            session: MockURLProtocol.makeSession()
        )
    }

    /// Serves the recorded fixtures by route; `override` answers first.
    private func serve(_ override: (@Sendable (URLRequest) -> (Int, Data, [String: String])?)? = nil) throws {
        let routes: [String: Data] = try [
            "/jsonapi.php/v1/courses/\(CoursewareFixtures.courseId)/courseware-units": CoursewareFixtures.data("units"),
            "/jsonapi.php/v1/courseware-structural-elements/1/descendants": CoursewareFixtures
                .data("descendants-unit1"),
            "/jsonapi.php/v1/courseware-structural-elements/2": CoursewareFixtures.data("element-2"),
            "/jsonapi.php/v1/file-refs/99690e62ae1330ff96cf7b220b07939f": CoursewareFixtures.data("file-ref-pdf")
        ]
        let etag = self.etag
        MockURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            if let (status, body, headers) = override?(request) {
                return (MockURLProtocol.jsonApiResponse(url: url, status: status, headers: headers), body)
            }
            guard let body = routes[url.path] else {
                return (MockURLProtocol.jsonApiResponse(url: url, status: 404), Data())
            }
            let headers = url.path.hasSuffix("/descendants") ? ["ETag": etag] : [:]
            return (MockURLProtocol.jsonApiResponse(url: url, headers: headers), body)
        }
    }

    private func unit() throws -> CoursewareUnit {
        try XCTUnwrap(CoursewareFixtures.units().first)
    }

    private func assertThrows(
        _ expected: CoursewareFailure,
        _ body: () async throws -> some Any,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(CoursewareFailure.classify(error), expected, file: file, line: line)
        }
    }

    // MARK: - Routes

    func test_requests_useTheDocumentedRoutesAndParameters() async throws {
        try self.serve()
        let client = self.client()
        let units = try await client.coursewareUnits(courseId: CoursewareFixtures.courseId)
        XCTAssertEqual(units.count, 2)
        _ = try await client.coursewareDescendants(rootId: "1", etag: nil)
        _ = try await client.coursewarePage(id: "2")
        _ = try await client.coursewareFileRef(id: "99690e62ae1330ff96cf7b220b07939f", orgId: "o")
        let queries = MockURLProtocol.recordedRequests.compactMap { $0.url?.query?.removingPercentEncoding }
        XCTAssertEqual(queries, [
            "include=structural-element&page[limit]=50",
            "page[limit]=200",
            "include=containers,containers.blocks"
        ])
        XCTAssertFalse(MockURLProtocol.recordedRequests.contains { $0.url?.path.contains("/children") == true })
    }

    func test_invalidIds_sendNothing() async throws {
        try self.serve()
        let client = self.client()
        await self.assertThrows(.invalidId) { try await client.coursewarePage(id: "../users/me") }
        await self.assertThrows(.invalidId) { try await client.coursewareDescendants(rootId: "1/2", etag: nil) }
        await self.assertThrows(.invalidId) { try await client.coursewareFileRef(id: "../x", orgId: "o") }
        await self.assertThrows(.invalidId) { try await client.coursewareUnits(courseId: "a/b") }
        XCTAssertTrue(MockURLProtocol.recordedRequests.isEmpty)
    }

    func test_unitPaging_followsSameOriginNextOnly() async throws {
        let first = #"{"data":[],"links":{"next":"/jsonapi.php/v1/courses/c1/courseware-units?page%5Boffset%5D=50&page%5Blimit%5D=50"}}"#
        let foreign = #"{"data":[],"links":{"next":"https://evil.example/jsonapi.php/v1/x"}}"#
        MockURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let body = url.query?.contains("offset") == true ? foreign : first
            return (MockURLProtocol.jsonApiResponse(url: url), Data(body.utf8))
        }
        _ = try await self.client().coursewareUnits(courseId: "c1")
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 2)
        XCTAssertTrue(MockURLProtocol.recordedRequests.allSatisfy { $0.url?.host == CoursewareFixtures.host })
    }

    // MARK: - Tree

    func test_tree_isConditional_and304KeepsTheTree() async throws {
        try self.serve { request in
            request.value(forHTTPHeaderField: "If-None-Match") == nil ? nil : (304, Data(), [:])
        }
        let store = CoursewareStore(epoch: SessionEpoch())
        let unit = try self.unit()
        let first = try await store.tree(unit: unit, orgId: "o", client: self.client())
        let second = try await store.tree(unit: unit, orgId: "o", client: self.client())
        XCTAssertEqual(first.value, second.value)
        XCTAssertFalse(second.isStale)
        XCTAssertEqual(MockURLProtocol.recordedRequests.last?.value(forHTTPHeaderField: "If-None-Match"), self.etag)
        XCTAssertNil(MockURLProtocol.recordedRequests.first?.value(forHTTPHeaderField: "If-None-Match"))
    }

    // MARK: - Pages and failures

    func test_page_isAskedOnEveryOpen() async throws {
        try self.serve()
        let store = CoursewareStore(epoch: SessionEpoch())
        _ = try await store.page(id: "2", orgId: "o", client: self.client())
        _ = try await store.page(id: "2", orgId: "o", client: self.client())
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 2)
    }

    func test_offline5xxAndRejected_serveTheSessionCopyMarkedStale() async throws {
        let store = CoursewareStore(epoch: SessionEpoch())
        try self.serve()
        let fresh = try await store.page(id: "2", orgId: "o", client: self.client())
        for fault in [TransportFault.offline, .html500, .maintenance503, .truncatedJson, .emptyBody200] {
            TransportFault.install(fault)
            let stale = try await store.page(id: "2", orgId: "o", client: self.client())
            XCTAssertTrue(stale.isStale, fault.rawValue)
            XCTAssertEqual(stale.value, fresh.value, fault.rawValue)
        }
    }

    func test_withoutSessionCopy_aFailureIsAnError() async {
        let store = CoursewareStore(epoch: SessionEpoch())
        TransportFault.install(.offline)
        await self.assertThrows(.transient) { try await store.page(id: "2", orgId: "o", client: self.client()) }
    }

    func test_401_neverServesTheOldState() async throws {
        let store = CoursewareStore(epoch: SessionEpoch())
        try self.serve()
        _ = try await store.page(id: "2", orgId: "o", client: self.client())
        let refreshes = LockedValue(0)
        MockURLProtocol
            .handler = { request in (MockURLProtocol.jsonApiResponse(url: request.url!, status: 401), Data()) }
        await self.assertThrows(.unauthorized) {
            try await store.page(id: "2", orgId: "o", client: self.client(refreshes: refreshes))
        }
        XCTAssertEqual(refreshes.value, 1, "one token refresh, then give up")
    }

    func test_loginPageInsteadOfJson_countsAsUnauthorized() async throws {
        let store = CoursewareStore(epoch: SessionEpoch())
        try self.serve()
        _ = try await store.page(id: "2", orgId: "o", client: self.client())
        try self.serve { _ in (200, Data("<!doctype html><html>Login</html>".utf8), ["Content-Type": "text/html"]) }
        await self.assertThrows(.unauthorized) { try await store.page(id: "2", orgId: "o", client: self.client()) }
    }

    func test_403and404_evictThePage() async throws {
        for status in [403, 404] {
            let store = CoursewareStore(epoch: SessionEpoch())
            try self.serve()
            _ = try await store.page(id: "2", orgId: "o", client: self.client())
            let body = try CoursewareFixtures.data(status == 403 ? "element-6-403" : "element-404")
            try self.serve { _ in (status, body, [:]) }
            await self.assertThrows(.unavailable) { try await store.page(id: "2", orgId: "o", client: self.client()) }
            TransportFault.install(.offline)
            await self.assertThrows(.transient) { try await store.page(id: "2", orgId: "o", client: self.client()) }
        }
    }

    func test_answerAbove5MiB_isRejected() async throws {
        let store = CoursewareStore(epoch: SessionEpoch())
        let huge = Data(repeating: 0x20, count: CoursewareLimits.maxResponseBytes + 1)
        try self.serve { _ in (200, huge, [:]) }
        await self.assertThrows(.rejected) { try await store.page(id: "2", orgId: "o", client: self.client()) }
    }

    func test_pageMemory_isAnLRUOf30PerInstitution() async throws {
        let body = try CoursewareFixtures.data("element-2")
        MockURLProtocol.handler = { request in
            let id = request.url!.lastPathComponent
            let text = String(decoding: body, as: UTF8.self).replacingOccurrences(
                of: "\"id\": \"2\"",
                with: "\"id\": \"\(id)\""
            )
            return (MockURLProtocol.jsonApiResponse(url: request.url!), Data(text.utf8))
        }
        let store = CoursewareStore(epoch: SessionEpoch())
        for id in 1 ... 31 {
            _ = try await store.page(id: String(id), orgId: "o", client: self.client())
        }
        TransportFault.install(.offline)
        let newest = try await store.page(id: "31", orgId: "o", client: self.client())
        XCTAssertTrue(newest.isStale, "the newest page is still in memory")
        await self.assertThrows(.transient) { try await store.page(id: "1", orgId: "o", client: self.client()) }
        await self.assertThrows(.transient) { try await store.page(id: "31", orgId: "p", client: self.client()) }
    }

    // MARK: - Units

    func test_units_areReusedFor15Minutes() async throws {
        try self.serve()
        let clock = LockedValue(Date(timeIntervalSince1970: 1_000_000))
        let store = CoursewareStore(epoch: SessionEpoch(), now: { clock.value })
        _ = try await store.units(courseId: CoursewareFixtures.courseId, orgId: "o", client: self.client())
        clock.mutate { $0 += 14 * 60 }
        _ = try await store.units(courseId: CoursewareFixtures.courseId, orgId: "o", client: self.client())
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1)
        clock.mutate { $0 += 2 * 60 }
        _ = try await store.units(courseId: CoursewareFixtures.courseId, orgId: "o", client: self.client())
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 2)
    }

    func test_signOut_emptiesTheMemory() async throws {
        try self.serve()
        let epoch = SessionEpoch()
        let store = CoursewareStore(epoch: epoch)
        _ = try await store.page(id: "2", orgId: "o", client: self.client())
        epoch.advance()
        TransportFault.install(.offline)
        await self.assertThrows(.transient) { try await store.page(id: "2", orgId: "o", client: self.client()) }
    }

    func test_fileRef_answeredAfterSignOut_isNotKept() async throws {
        let epoch = SessionEpoch()
        let store = CoursewareStore(epoch: epoch)
        let id = "99690e62ae1330ff96cf7b220b07939f"
        try self.serve { _ in epoch.advance(); return nil }

        do {
            _ = try await store.fileRef(id: id, orgId: "o", client: self.client())
            XCTFail("the answer belongs to the previous account")
        } catch is CancellationError {}
    }

    func test_failureClassification() {
        XCTAssertEqual(CoursewareFailure.classify(JsonApiError(status: 429)), .transient)
        XCTAssertEqual(CoursewareFailure.classify(JsonApiError(status: 502)), .transient)
        XCTAssertEqual(CoursewareFailure.classify(JsonApiError(status: -1, code: "transport")), .transient)
        XCTAssertEqual(CoursewareFailure.classify(JsonApiError(status: -1, code: "too_large")), .rejected)
        XCTAssertEqual(CoursewareFailure.classify(JsonApiError(status: 400)), .refused)
        XCTAssertEqual(CoursewareFailure.classify(URLError(.userAuthenticationRequired)), .unauthorized)
        XCTAssertFalse(CoursewareFailure.unauthorized.servesStaleCopy)
        XCTAssertFalse(CoursewareFailure.unavailable.servesStaleCopy)
    }

    /// Errors of the file content (pictures, media) are told apart: only an
    /// authorisation failure reads as "signed out"; a withdrawn file or a
    /// spoilt body leads to the web.
    func test_downloadFailureClassification() {
        let cases: [(FileDownloadError, CoursewareFailure)] = [
            (.notDownloadable, .unavailable),
            (.httpError(status: 403), .unavailable),
            (.httpError(status: 404), .unavailable),
            (.httpError(status: 401), .unauthorized),
            (.notAuthenticated, .unauthorized),
            (.httpError(status: 503), .transient),
            (.transport("offline"), .transient),
            (.serverOutput, .rejected),
            (.localStorage("full"), .refused)
        ]
        for (error, expected) in cases {
            XCTAssertEqual(CoursewareFailure.classify(error), expected, "\(error)")
        }
    }

    /// The record is only read, never stored: a file-ref without `parent`
    /// is still usable.
    func test_fileRef_withoutParent_isStillRead() async throws {
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: CoursewareFixtures.data("file-ref-image")) as? [String: Any]
        )
        var data = try XCTUnwrap(object["data"] as? [String: Any])
        var relationships = try XCTUnwrap(data["relationships"] as? [String: Any])
        relationships["parent"] = ["data": NSNull()]
        data["relationships"] = relationships
        object["data"] = data
        let body = try JSONSerialization.data(withJSONObject: object)
        MockURLProtocol.handler = { request in
            try (MockURLProtocol.jsonApiResponse(url: XCTUnwrap(request.url)), body)
        }
        let fileRef = try await self.client().coursewareFileRef(id: "c86a2f0fcf5e9418296413f3d37aa5e5", orgId: "o")
        XCTAssertEqual(fileRef.name, "diagramm.png")
        XCTAssertEqual(fileRef.mimeType, "image/png")
        XCTAssertTrue(fileRef.isDownloadable)
    }
}
