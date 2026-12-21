//
//  PairingRedemptionTests.swift
//  StudIpPlatform / Tests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Redeeming a pairing code: the grant request, the stored tokens, and the
//  answers of the plugin's token endpoint for a used or expired code, a
//  rate limit and switched-off pairing.
//

import StudIpCore
@testable import StudIpPlatform
import XCTest

final class PairingRedemptionTests: XCTestCase {
    private static let organization = Organization(
        id: "studip.example.org",
        title: "Musterstadt",
        shortTitle: "",
        jsonApiBaseUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/")!,
        oauth2AuthorizeUrl: URL(string: "https://studip.example.org/dispatch.php/api/oauth2/authorize")!,
        oauth2TokenUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/app-connect/token")!,
        oauth2ClientId: "7",
        oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
        oauth2Scopes: ["api"],
        studipVersion: "6.3",
        features: []
    )
    private static let code = PairingCode("7K2M9QX4T8WZ3RBN6FJ5HCDV0A")!
    private static let device = DeviceIdentity(deviceId: "6f1c2b4a-8d3e-4f5a-9b7c-0d1e2f3a4b5c", name: "Bodo's iPhone+")

    override func setUp() {
        super.setUp()
        PairingStubURLProtocol.reset()
    }

    override func tearDown() {
        PairingStubURLProtocol.reset()
        super.tearDown()
    }

    private func makeService() -> (OAuth2AuthService, InMemoryTokenStorage) {
        let storage = InMemoryTokenStorage()
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: PairingStubURLProtocol.makeSession(),
            appVersion: "1.4.0",
            configurationProvider: { _ in throw AuthError.notAuthenticated }
        )
        return (service, storage)
    }

    private static func answer(status: Int, body: String) {
        PairingStubURLProtocol.handler = { request in
            PairingStubURLProtocol.record(request)
            let response = HTTPURLResponse(
                url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(body.utf8))
        }
    }

    func test_success_postsTheGrant_andStoresTheTokens() async throws {
        Self.answer(
            status: 200,
            body: #"{"token_type":"Bearer","expires_in":3600,"access_token":"acc","refresh_token":"ref"}"#
        )
        let (service, storage) = self.makeService()

        let result = try await service.redeemPairingCode(Self.code, for: Self.organization, device: Self.device)
        let tokens = result.tokens

        XCTAssertNil(result.confirmedNoticeVersion, "an older plugin names no notice")
        XCTAssertEqual(tokens.accessToken, "acc")
        XCTAssertEqual(tokens.refreshToken, "ref")
        let stored = try await storage.loadTokens(for: Self.organization.id)
        XCTAssertEqual(stored?.accessToken, "acc")

        let request = try XCTUnwrap(PairingStubURLProtocol.requests.first)
        XCTAssertEqual(request.url?.absoluteString, "https://studip.example.org/jsonapi.php/v1/app-connect/token")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-App-Version"), "1.4.0")
        let form = try Self.form(of: request)
        XCTAssertEqual(form, [
            "grant_type": "urn:studip:app-connect:pairing",
            "client_id": "7",
            "code": "7K2M9QX4T8WZ3RBN6FJ5HCDV0A",
            "device_id": "6f1c2b4a-8d3e-4f5a-9b7c-0d1e2f3a4b5c",
            "device_name": "Bodo's iPhone+",
            "platform": "ios"
        ])
    }

    func test_confirmedNotice_isTakenOver_whenWellFormed() async throws {
        let longest = String(repeating: "a", count: 64)
        for (value, expected) in [
            (#""3f2a9c1b7d40""#, "3f2a9c1b7d40"), (#""\#(longest)""#, longest),
            (#""\#(longest)a""#, nil), (#""""#, nil), ("7", nil), ("null", nil), (#"["v1"]"#, nil)
        ] as [(String, String?)] {
            Self.answer(status: 200, body: #"{"access_token":"acc","app_connect_disclaimer":\#(value)}"#)
            let result = try await self.makeService().0
                .redeemPairingCode(Self.code, for: Self.organization, device: Self.device)
            XCTAssertEqual(result.confirmedNoticeVersion, expected, value)
            XCTAssertEqual(result.tokens.accessToken, "acc", value)
        }
    }

    func test_usedOrExpiredCode_isRejected_andStoresNothing() async throws {
        Self.answer(
            status: 400,
            body: #"{"error":"invalid_grant","error_description":"The provided authorization grant"}"#
        )
        let (service, storage) = self.makeService()
        await Self.assertRedeem(service, fails: .codeRejected)
        let stored = try await storage.loadTokens(for: Self.organization.id)
        XCTAssertNil(stored)
    }

    /// The plugin answers a person it keeps out like a dead code and names
    /// the reason next to it.
    func test_refusedAppAccess_namesTheReason() async {
        Self.answer(status: 400, body: #"{"error":"invalid_grant","app_connect_code":"app-connect-access-blocked"}"#)
        await Self.assertRedeem(self.makeService().0, fails: .accessRefused(.blocked))
        Self.answer(status: 400, body: #"{"error":"invalid_grant","app_connect_code":"app-connect-access-privileged"}"#)
        await Self.assertRedeem(self.makeService().0, fails: .accessRefused(.privileged))
        Self.answer(status: 400, body: #"{"error":"invalid_grant","app_connect_code":"app-connect-new-reason"}"#)
        await Self.assertRedeem(self.makeService().0, fails: .codeRejected)
    }

    func test_rateLimit_isSlowDown() async {
        Self.answer(status: 429, body: #"{"error":"slow_down","error_description":"Too many failed attempts"}"#)
        await Self.assertRedeem(self.makeService().0, fails: .rateLimited)
    }

    func test_switchedOffPairing_isDisabled() async {
        Self.answer(status: 400, body: #"{"error":"unsupported_grant_type"}"#)
        await Self.assertRedeem(self.makeService().0, fails: .pairingDisabled)
        Self.answer(status: 404, body: #"{"errors":[{"status":"404","code":"app-connect-disabled"}]}"#)
        await Self.assertRedeem(self.makeService().0, fails: .pairingDisabled)
    }

    func test_otherRefusals_andServerErrors() async {
        Self.answer(status: 401, body: #"{"error":"invalid_client"}"#)
        await Self.assertRedeem(self.makeService().0, fails: .refused)
        Self.answer(status: 400, body: #"{"error":"invalid_request"}"#)
        await Self.assertRedeem(self.makeService().0, fails: .refused)
        Self.answer(status: 500, body: "<html>")
        await Self.assertRedeem(self.makeService().0, fails: .unreachable)
        Self.answer(status: 200, body: "<html>")
        await Self.assertRedeem(self.makeService().0, fails: .unreachable)
    }

    func test_offline_isUnreachable() async {
        PairingStubURLProtocol.handler = nil
        await Self.assertRedeem(self.makeService().0, fails: .unreachable)
    }

    func test_formEncoding_escapesReservedCharacters() {
        XCTAssertEqual(FormEncoding.encode([("a b", "x+y&z=ä")]), "a%20b=x%2By%26z%3D%C3%A4")
    }

    // MARK: - Helpers

    private static func assertRedeem(
        _ service: OAuth2AuthService,
        fails expected: PairingError,
        line: UInt = #line
    ) async {
        do {
            _ = try await service.redeemPairingCode(self.code, for: self.organization, device: self.device)
            XCTFail("expected \(expected)", line: line)
        } catch {
            XCTAssertEqual(error as? PairingError, expected, line: line)
        }
    }

    private static func form(of request: URLRequest) throws -> [String: String] {
        let body = try XCTUnwrap(request.httpBody ?? PairingStubURLProtocol.bodies.first)
        let text = try XCTUnwrap(String(data: body, encoding: .utf8))
        var result: [String: String] = [:]
        for pair in text.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map { String($0).removingPercentEncoding ?? "" }
            result[parts[0]] = parts.count > 1 ? parts[1] : ""
        }
        return result
    }
}

private final class PairingStubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) static var requests: [URLRequest] = []
    nonisolated(unsafe) static var bodies: [Data] = []

    static func reset() {
        self.handler = nil
        self.requests = []
        self.bodies = []
    }

    static func record(_ request: URLRequest) {
        self.requests.append(request)
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 1_024)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                guard count > 0 else { break }
                data.append(buffer, count: count)
            }
            self.bodies.append(data)
        }
    }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PairingStubURLProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler else {
            self.client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let (response, data) = handler(self.request)
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: data)
        self.client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
