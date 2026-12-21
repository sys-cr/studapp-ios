//
//  OAuth2AuthServiceLogoutTests.swift
//  StudIpPlatform / Tests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Signing out must never wait on the network. The optional RFC 7009
//  revoke needs the organisation's configuration, which the app fetches
//  from the directory over HTTP – so the token clear runs first and the
//  revoke is left to a background task.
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
                // Stands in for the directory fetch on a dead link.
                try await Task.sleep(for: .seconds(60))
                throw AuthError.notAuthenticated
            }
        )

        let start = ContinuousClock.now
        try await service.logout(for: Self.orgId)
        let elapsed = ContinuousClock.now - start

        let remaining = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNil(remaining, "logout must clear the tokens")
        XCTAssertLessThan(elapsed, .seconds(1), "logout must not wait for the directory")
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
        let organization = try Organization(
            id: Self.orgId,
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
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: RevokeStubURLProtocol.makeSession(),
            configurationProvider: { _ in try OAuth2Configuration(organization: organization) }
        )

        try await service.logout(for: Self.orgId)

        await self.fulfillment(of: [revoked], timeout: 5)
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
