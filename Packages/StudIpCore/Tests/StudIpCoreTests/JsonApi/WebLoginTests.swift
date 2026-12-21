//
//  WebLoginTests.swift
//  StudIpCore / Tests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class WebLoginTests: StudIpTestCase {
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private static let webRoot = URL(string: "https://hs.example/")!

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    // MARK: - Request

    func test_theTicketIsAskedForAtThePluginRouteWithTheReturnPath() async throws {
        let answer = #"{"data":{"url":"https://hs.example/plugins.php/appconnect/web/enter#t","expiresIn":60}}"#
        MockURLProtocol.handler = { request in
            (MockURLProtocol.jsonApiResponse(url: request.url!, status: 201), Data(answer.utf8))
        }

        let url = await self.makeClient().webLoginUrl(returnTo: "dispatch.php/course/details?sem_id=c1")

        XCTAssertEqual(url?.absoluteString, "https://hs.example/plugins.php/appconnect/web/enter#t")
        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/jsonapi.php/v1/app-connect/web-login")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: Self.body(of: request)) as? [String: String])
        XCTAssertEqual(body, ["return_to": "dispatch.php/course/details?sem_id=c1"])
    }

    func test_withoutReturnPathTheBodyIsEmpty() async throws {
        MockURLProtocol.handler = { request in
            (
                MockURLProtocol.jsonApiResponse(url: request.url!, status: 201),
                Data(#"{"data":{"url":"https://hs.example/x"}}"#.utf8)
            )
        }

        _ = await self.makeClient().webLoginUrl(returnTo: nil)

        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(String(decoding: Self.body(of: request), as: UTF8.self), "{}")
    }

    func test_aRefusalOrBrokenAnswerGivesNoUrl() async {
        let cases: [(Int, String)] = [
            (404, #"{"errors":[{"status":"404"}]}"#),
            (400, #"{"errors":[{"status":"400"}]}"#),
            (429, #"{"errors":[{"status":"429"}]}"#),
            (201, "<html></html>"),
            (201, #"{"data":{}}"#),
            (201, #"{"data":{"url":"http://hs.example/plugins.php/appconnect/web/enter#t"}}"#),
            // The answer decides where the browser goes: only the site
            // the app is signed in to may be named.
            (201, #"{"data":{"url":"https://evil.example/plugins.php/appconnect/web/enter#t"}}"#),
            (201, #"{"data":{"url":"https://hs.example.evil.test/enter#t"}}"#),
            (201, #"{"data":{"url":"https://user@evil.example/enter#t"}}"#),
            // Another port of the same host is another server.
            (201, #"{"data":{"url":"https://hs.example:8443/plugins.php/appconnect/web/enter#t"}}"#)
        ]
        for (status, body) in cases {
            MockURLProtocol.reset()
            MockURLProtocol.handler = { request in
                (MockURLProtocol.jsonApiResponse(url: request.url!, status: status), Data(body.utf8))
            }
            let url = await self.makeClient().webLoginUrl(returnTo: "index.php")
            XCTAssertNil(url, "\(status) \(body)")
        }
    }

    func test_theDefaultPortAndTheHostsCaseStillNameTheSite() async {
        for ticket in [
            "https://hs.example:443/plugins.php/appconnect/web/enter#t",
            "https://HS.Example/plugins.php/appconnect/web/enter#t"
        ] {
            MockURLProtocol.reset()
            MockURLProtocol.handler = { request in
                (
                    MockURLProtocol.jsonApiResponse(url: request.url!, status: 201),
                    Data(#"{"data":{"url":"\#(ticket)"}}"#.utf8)
                )
            }
            let url = await self.makeClient().webLoginUrl(returnTo: "index.php")
            XCTAssertEqual(url?.absoluteString, ticket)
        }
    }

    func test_onASiteBelowAPath_onlyATicketInsideItIsAccepted() {
        let site = URL.assert("https://hs.example/studip/jsonapi.php/v1/")
        func decode(_ ticket: String) -> URL? {
            JsonApiClient.decodeWebLoginUrl(from: Data(#"{"data":{"url":"\#(ticket)"}}"#.utf8), site: site)
        }
        XCTAssertEqual(
            decode("https://hs.example/studip/plugins.php/appconnect/web/enter#t")?.absoluteString,
            "https://hs.example/studip/plugins.php/appconnect/web/enter#t"
        )
        for outside in [
            "https://hs.example/plugins.php/appconnect/web/enter#t",
            "https://hs.example/other/plugins.php/appconnect/web/enter#t",
            "https://hs.example/studip/../other/enter#t",
            "https://hs.example/studip/%2E%2E/other/enter#t"
        ] {
            XCTAssertNil(decode(outside), outside)
        }
    }

    func test_aTransportFailureGivesNoUrl() async {
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        let url = await self.makeClient().webLoginUrl(returnTo: "index.php")
        XCTAssertNil(url)
    }

    // MARK: - Return path

    func test_theReturnPathIsRelativeToTheWebRootWithItsQuery() throws {
        let target = try XCTUnwrap(URL(string: "https://hs.example/dispatch.php/course/forum/topics?cid=abc"))
        XCTAssertEqual(
            WebLoginCapability.returnPath(for: target, webRoot: Self.webRoot),
            "dispatch.php/course/forum/topics?cid=abc"
        )
    }

    func test_theReturnPathHonoursAWebRootBelowTheHost() throws {
        let root = try XCTUnwrap(URL(string: "https://hs.example/studip"))
        let target = try XCTUnwrap(URL(string: "https://hs.example/studip/plugins.php/courseware?cid=1"))
        XCTAssertEqual(WebLoginCapability.returnPath(for: target, webRoot: root), "plugins.php/courseware?cid=1")
    }

    func test_theWebRootReturnsToTheStartPage() throws {
        XCTAssertEqual(WebLoginCapability.returnPath(for: Self.webRoot, webRoot: Self.webRoot), "")
        let root = try XCTUnwrap(URL(string: "https://hs.example/studip/"))
        XCTAssertEqual(
            try WebLoginCapability.returnPath(for: root, webRoot: XCTUnwrap(URL(string: "https://hs.example/studip"))),
            ""
        )
    }

    func test_anEmptyReturnPathSendsAnEmptyBody() async throws {
        MockURLProtocol.handler = { request in
            (
                MockURLProtocol.jsonApiResponse(url: request.url!, status: 201),
                Data(#"{"data":{"url":"https://hs.example/x"}}"#.utf8)
            )
        }

        _ = await self.makeClient().webLoginUrl(returnTo: "")

        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(String(decoding: Self.body(of: request), as: UTF8.self), "{}")
    }

    func test_noReturnPathOutsideTheSiteOrForOtherPages() throws {
        let outside = [
            "https://other.example/dispatch.php/course/details?sem_id=1",
            "http://hs.example/dispatch.php/course/details?sem_id=1",
            "https://hs.example:8443/dispatch.php/course/details",
            "https://hs.example/assets/file.pdf",
            "https://hs.example/dispatch.php/../../etc/passwd",
            "https://hs.example/?x=1"
        ]
        for string in outside {
            XCTAssertNil(
                try WebLoginCapability.returnPath(for: XCTUnwrap(URL(string: string)), webRoot: Self.webRoot),
                string
            )
        }
    }

    // MARK: - Discovery

    func test_theFeatureIsKnownAtItsRouteInVersionOne() {
        XCTAssertEqual(DiscoveryPayload.Features.routedFeatures["webLogin"]?.version, 1)
        XCTAssertEqual(DiscoveryPayload.Features.routedFeatures["webLogin"]?.route, "app-connect/web-login")
    }

    // MARK: - Token refresh

    func test_anExpiredToken_isRefreshedOnceAndTheTicketAskedAgain() async throws {
        let requests = LockedValue(0)
        let refreshes = LockedValue(0)
        let answer = #"{"data":{"url":"https://hs.example/plugins.php/appconnect/web/enter#t","expiresIn":60}}"#
        MockURLProtocol.handler = { request in
            requests.mutate { $0 += 1 }
            if requests.value == 1 {
                return (MockURLProtocol.jsonApiResponse(url: request.url!, status: 401), Data())
            }
            return (MockURLProtocol.jsonApiResponse(url: request.url!, status: 201), Data(answer.utf8))
        }
        let client = JsonApiClient(
            baseURL: Self.baseURL,
            tokenProvider: { "test-token" },
            onUnauthorized: { refreshes.mutate { $0 += 1 } },
            session: MockURLProtocol.makeSession()
        )

        let url = await client.webLoginUrl(returnTo: "dispatch.php/course/details?sem_id=c1")

        XCTAssertEqual(url?.absoluteString, "https://hs.example/plugins.php/appconnect/web/enter#t")
        XCTAssertEqual(requests.value, 2)
        XCTAssertEqual(refreshes.value, 1)
        let retried = try XCTUnwrap(MockURLProtocol.recordedRequests.last)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: Self.body(of: retried)) as? [String: String])
        XCTAssertEqual(body, ["return_to": "dispatch.php/course/details?sem_id=c1"], "the retry carries the body")
    }

    func test_aPersistent401_givesNoUrlAfterOneRefresh() async {
        let requests = LockedValue(0)
        let refreshes = LockedValue(0)
        MockURLProtocol.handler = { request in
            requests.mutate { $0 += 1 }
            return (MockURLProtocol.jsonApiResponse(url: request.url!, status: 401), Data())
        }
        let client = JsonApiClient(
            baseURL: Self.baseURL,
            tokenProvider: { "test-token" },
            onUnauthorized: { refreshes.mutate { $0 += 1 } },
            session: MockURLProtocol.makeSession()
        )

        let url = await client.webLoginUrl(returnTo: "index.php")

        XCTAssertNil(url)
        XCTAssertEqual(requests.value, 2, "one original request plus exactly one retry")
        XCTAssertEqual(refreshes.value, 1)
    }

    func test_aFailedRefresh_givesNoUrl() async {
        MockURLProtocol.handler = { request in
            (MockURLProtocol.jsonApiResponse(url: request.url!, status: 401), Data())
        }
        let client = JsonApiClient(
            baseURL: Self.baseURL,
            tokenProvider: { "test-token" },
            onUnauthorized: { throw JsonApiError(status: 400, code: "invalid_grant") },
            session: MockURLProtocol.makeSession()
        )

        let url = await client.webLoginUrl(returnTo: "index.php")

        XCTAssertNil(url)
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1)
    }

    // MARK: - Helpers

    private func makeClient() -> JsonApiClient {
        JsonApiClient(baseURL: Self.baseURL, tokenProvider: { "test-token" }, session: MockURLProtocol.makeSession())
    }

    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            guard read > 0 else { break }
            data.append(buffer, count: read)
        }
        return data
    }
}
