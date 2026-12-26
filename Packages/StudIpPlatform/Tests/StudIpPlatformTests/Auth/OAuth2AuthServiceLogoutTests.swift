//
//  OAuth2AuthServiceLogoutTests.swift
//  StudIpPlatform / Tests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Signing out must never wait on the network, and the token clear must
//  not depend on the optional RFC 7009 revoke. The revoke's endpoint comes
//  from the stored session, so it is resolved before logout returns – the
//  caller deletes that session next – and only the request is detached.
//

import StudIpCore
@testable import StudIpPlatform
import XCTest

final class OAuth2AuthServiceLogoutTests: XCTestCase {
    private static let orgId = "test-org"

    private static let storedTokens = OAuth2Tokens(
        accessToken: "access",
        refreshToken: "refresh",
        expiresAt: Date(timeIntervalSinceNow: 3_600),
        scope: ["openid"],
        tokenType: "Bearer",
        sub: "user-123"
    )

    func test_logout_clearsTokens_whenConfigurationNeverArrives() async throws {
        let storage = InMemoryTokenStorage()
        try await storage.saveTokens(Self.storedTokens, for: Self.orgId)
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: .shared,
            configurationProvider: { _ in
                try await Task.sleep(for: .seconds(60))
                throw AuthError.notAuthenticated
            }
        )

        let logout = Task { try await service.logout(for: Self.orgId) }
        defer { logout.cancel() }
        let deadline = ContinuousClock.now + .seconds(5)
        while try await storage.loadTokens(for: Self.orgId) != nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }

        let remaining = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNil(remaining, "the clear must not depend on the configuration")
    }

    func test_logout_clearsTokens_whenTheConfigurationFails() async throws {
        let storage = InMemoryTokenStorage()
        try await storage.saveTokens(Self.storedTokens, for: Self.orgId)
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: .shared,
            configurationProvider: { _ in throw AuthError.notAuthenticated }
        )

        try await service.logout(for: Self.orgId)

        let remaining = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNil(remaining)
    }

    /// The caller wipes the session right after logout returns; the endpoint
    /// must have been read by then.
    func test_logout_readsTheConfigurationBeforeItReturns() async throws {
        let storage = InMemoryTokenStorage()
        try await storage.saveTokens(Self.storedTokens, for: Self.orgId)
        let reads = ReadCounter()
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: RevokeStubURLProtocol.makeSession(),
            configurationProvider: { _ in
                try await Task.sleep(for: .milliseconds(50))
                await reads.record()
                throw AuthError.notAuthenticated
            }
        )

        try await service.logout(for: Self.orgId)

        let count = await reads.count
        XCTAssertEqual(count, 1)
    }

    /// An abandoned sign-in has no session the provider could read.
    func test_logoutOfAnOrganization_revokesWithoutAStoredSession() async throws {
        let storage = InMemoryTokenStorage()
        let tokens = OAuth2Tokens(
            accessToken: "access",
            refreshToken: "re+f/r&e=sh%",
            expiresAt: Date(timeIntervalSinceNow: 3_600),
            scope: ["api"]
        )
        try await storage.saveTokens(tokens, for: Self.orgId)
        let revoked = self.expectation(description: "revocation request")
        RevokeStubURLProtocol.onRequest = { request in
            XCTAssertEqual(
                Self.body(of: request),
                "token=re%2Bf%2Fr%26e%3Dsh%25&token_type_hint=refresh_token&client_id=7"
            )
            revoked.fulfill()
        }
        defer { RevokeStubURLProtocol.onRequest = nil }
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: RevokeStubURLProtocol.makeSession(),
            configurationProvider: { _ in throw AuthError.notAuthenticated }
        )

        try await service.logout(organization: Self.makeOrganization())

        await self.fulfillment(of: [revoked], timeout: 5)
        let remaining = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNil(remaining)
    }

    /// An abandoned sign-in goes through no teardown that would do it.
    func test_logoutOfAnOrganization_forgetsTheDeviceIdAndTheAppAttestKey() async throws {
        let deviceIds = InMemoryDeviceIdStore()
        let deviceId = try deviceIds.deviceId(for: Self.orgId)
        let keys = InMemoryAppAttestKeyStore()
        try keys.save("key-1", for: Self.orgId)
        let service = OAuth2AuthService(
            storage: InMemoryTokenStorage(),
            urlSession: RevokeStubURLProtocol.makeSession(),
            attestor: AppAttestDeviceAttestor(
                provider: MockAppAttestProvider(), keys: keys, fetchChallenge: { _ in "" }
            ),
            deviceIds: deviceIds,
            configurationProvider: { _ in throw AuthError.notAuthenticated }
        )

        try await service.logout(organization: Self.makeOrganization())

        XCTAssertNil(keys.keyId(for: Self.orgId))
        XCTAssertNotEqual(try deviceIds.deviceId(for: Self.orgId), deviceId)
    }

    /// URLProtocol hands the body over as a stream.
    private static func body(of request: URLRequest) -> String {
        guard let stream = request.httpBodyStream else {
            return String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1_024)
        while true {
            let read = stream.read(&buffer, maxLength: buffer.count)
            guard read > 0 else { break }
            data.append(buffer, count: read)
        }
        return String(decoding: data, as: UTF8.self)
    }

    func test_logout_withoutTokens_succeeds() async throws {
        let storage = InMemoryTokenStorage()
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: .shared,
            configurationProvider: { _ in throw AuthError.notAuthenticated }
        )

        try await service.logout(for: Self.orgId)

        let remaining = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNil(remaining)
    }

    func test_logout_revokesAtTheEndpointTheDiscoveryAnnounced() async throws {
        let storage = InMemoryTokenStorage()
        try await storage.saveTokens(Self.storedTokens, for: Self.orgId)
        let revoked = self.expectation(description: "revocation request")
        RevokeStubURLProtocol.onRequest = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.absoluteString, "https://studip.example.org/jsonapi.php/v1/app-connect/revoke")
            revoked.fulfill()
        }
        defer { RevokeStubURLProtocol.onRequest = nil }
        let organization = try Self.makeOrganization()
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: RevokeStubURLProtocol.makeSession(),
            configurationProvider: { _ in try OAuth2Configuration(organization: organization) }
        )

        try await service.logout(for: Self.orgId)

        await self.fulfillment(of: [revoked], timeout: 5)
    }

    private static func makeOrganization() throws -> Organization {
        try Organization(
            id: self.orgId,
            title: "Universität Musterstadt",
            shortTitle: "UMS",
            jsonApiBaseUrl: XCTUnwrap(URL(string: "https://studip.example.org/jsonapi.php/v1/")),
            oauth2AuthorizeUrl: XCTUnwrap(
                URL(string: "https://studip.example.org/dispatch.php/api/oauth2/authorize")
            ),
            oauth2TokenUrl: XCTUnwrap(URL(string: "https://studip.example.org/jsonapi.php/v1/app-connect/token")),
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.2",
            features: [],
            oauth2RevocationUrl: XCTUnwrap(
                URL(string: "https://studip.example.org/jsonapi.php/v1/app-connect/revoke")
            )
        )
    }
}

private actor ReadCounter {
    private(set) var count = 0

    func record() {
        self.count += 1
    }
}

/// Answers every request with `200` and reports it.
private final class RevokeStubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var onRequest: (@Sendable (URLRequest) -> Void)?

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RevokeStubURLProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.onRequest?(self.request)
        let response = HTTPURLResponse(
            url: self.request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: Data())
        self.client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
