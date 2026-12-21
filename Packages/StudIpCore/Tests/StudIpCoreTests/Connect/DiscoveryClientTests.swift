//
//  DiscoveryClientTests.swift
//  StudIpCoreTests / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Transport side of the discovery: conditional requests, status codes,
//  size and time limits.
//

@testable import StudIpCore
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

final class DiscoveryClientTests: StudIpTestCase {
    private var address: InstanceAddress!

    override func setUpWithError() throws {
        try super.setUpWithError()
        MockURLProtocol.reset()
        self.address = try InstanceAddress(authority: "studip.example.org", allowLoopback: false)
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private static let body = Data("""
    {"payloadVersion":1,
     "instance":{"name":"Musterstadt","baseUrl":"https://studip.example.org",
                 "jsonApiUrl":"https://studip.example.org/jsonapi.php/v1","studipVersion":"6.3"},
     "oauth2":{"clientId":"7","authorizationEndpoint":"https://studip.example.org/dispatch.php/api/oauth2/authorize",
               "tokenEndpoint":"https://studip.example.org/jsonapi.php/v1/app-connect/token","pkce":"S256",
               "scopes":["api"]},
     "pairing":{"version":1}}
    """.utf8)

    private static func response(
        _ request: URLRequest,
        status: Int,
        headers: [String: String] = [:]
    ) -> HTTPURLResponse {
        HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    private func client(timeout: Duration = .seconds(5)) -> DiscoveryClient {
        DiscoveryClient(session: MockURLProtocol.makeSession(), timeout: timeout)
    }

    func test_fetchesTheDiscoveryPath() async throws {
        MockURLProtocol.handler = { (Self.response($0, status: 200), Self.body) }
        let discovery = try await self.client().discover(self.address)
        XCTAssertEqual(discovery.organization.id, "studip.example.org")
        XCTAssertTrue(discovery.supportsPairing)
        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(request.url?.absoluteString, "https://studip.example.org/jsonapi.php/v1/app-connect/discovery")
        XCTAssertNil(request.value(forHTTPHeaderField: "If-None-Match"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    }

    func test_announcesTheAppVersion_whenGiven() async throws {
        MockURLProtocol.handler = { (Self.response($0, status: 200), Self.body) }
        let client = DiscoveryClient(session: MockURLProtocol.makeSession(), appVersion: "1.4.0")
        _ = try await client.discover(self.address)
        _ = try await self.client().discover(self.address)
        let versions = MockURLProtocol.recordedRequests.map { $0.value(forHTTPHeaderField: "X-App-Version") }
        XCTAssertEqual(versions, ["1.4.0", nil])
    }

    func test_secondRequest_isConditional_andA304ReusesTheAnswer() async throws {
        MockURLProtocol.handler = { request in
            if request.value(forHTTPHeaderField: "If-None-Match") == "\"v1\"" {
                return (Self.response(request, status: 304, headers: ["ETag": "\"v1\""]), Data())
            }
            return (Self.response(request, status: 200, headers: ["ETag": "\"v1\""]), Self.body)
        }
        let client = self.client()
        let first = try await client.discover(self.address)
        let second = try await client.discover(self.address)
        XCTAssertEqual(first, second)
        XCTAssertEqual(MockURLProtocol.recordedRequests.last?.value(forHTTPHeaderField: "If-None-Match"), "\"v1\"")
    }

    func test_304WithoutACachedAnswer_isUnreachable() async {
        MockURLProtocol.handler = { (Self.response($0, status: 304), Data()) }
        await self.assertDiscovery(fails: .unreachable)
    }

    func test_404_meansNoAppConnection() async {
        MockURLProtocol.handler = { request in
            (Self.response(request, status: 404), Data(#"{"errors":[{"code":"app-connect-disabled"}]}"#.utf8))
        }
        await self.assertDiscovery(fails: .notAvailable)
    }

    func test_serverErrorOrOffline_isUnreachable() async {
        MockURLProtocol.handler = { (Self.response($0, status: 503), Data()) }
        await self.assertDiscovery(fails: .unreachable)
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        await self.assertDiscovery(fails: .unreachable)
    }

    func test_oversizedAnswer_isRejected() async {
        MockURLProtocol.handler = { (Self.response($0, status: 200), Data(count: DiscoveryClient.maxBytes + 1)) }
        await self.assertDiscovery(fails: .invalid(.tooLarge))
    }

    func test_invalidAnswer_isNotCached() async throws {
        let client = self.client()
        MockURLProtocol.handler = { (Self.response($0, status: 200, headers: ["ETag": "\"bad\""]), Data("{}".utf8)) }
        await self.assertDiscovery(fails: .invalid(.malformed), client: client)
        MockURLProtocol.handler = { (Self.response($0, status: 200), Self.body) }
        _ = try await client.discover(self.address)
        XCTAssertNil(MockURLProtocol.recordedRequests.last?.value(forHTTPHeaderField: "If-None-Match"))
    }

    func test_slowAnswer_timesOut() async {
        MockURLProtocol.handler = { request in
            Thread.sleep(forTimeInterval: 1)
            return (Self.response(request, status: 200), Self.body)
        }
        await self.assertDiscovery(fails: .unreachable, client: self.client(timeout: .milliseconds(100)))
    }

    private func assertDiscovery(
        fails expected: DiscoveryError,
        client: DiscoveryClient? = nil,
        line: UInt = #line
    ) async {
        do {
            _ = try await (client ?? self.client()).discover(self.address)
            XCTFail("expected \(expected)", line: line)
        } catch {
            XCTAssertEqual(error as? DiscoveryError, expected, line: line)
        }
    }
}
