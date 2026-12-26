//
//  OAuth2AuthServiceRefreshTests.swift
//  StudIpPlatform / Tests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for the `refresh(for:)` method.
//
//  Covers the happy path plus the dead-grant classification: Stud.IP 6.2
//  answers a dead/expired refresh token with an HTML 500 page instead of
//  the RFC 6749 error JSON. Both dead-grant shapes (400 + invalid_grant,
//  HTML 500) must clear the stored tokens and fire the session-expiration
//  handler; transient failures must keep the tokens and stay silent.
//

import StudIpCore
@testable import StudIpPlatform
import XCTest

final class OAuth2AuthServiceRefreshTests: XCTestCase {
    private static let orgId = "test-org"
    private static let tokenUrl = URL(string: "https://example.org/oauth2/token")!

    private static let storedTokens = OAuth2Tokens(
        accessToken: "access-old",
        refreshToken: "refresh-old",
        expiresAt: Date(timeIntervalSinceNow: -60),
        scope: ["openid"],
        tokenType: "Bearer",
        sub: "user-123"
    )

    override func setUp() {
        super.setUp()
        RefreshStubURLProtocol.reset()
    }

    override func tearDown() {
        RefreshStubURLProtocol.reset()
        super.tearDown()
    }

    /// Builds an `OAuth2AuthService` with in-memory storage pre-seeded with
    /// `storedTokens` and a stubbed URLSession.
    private func makeService() async throws -> (service: OAuth2AuthService, storage: InMemoryTokenStorage) {
        let storage = InMemoryTokenStorage()
        try await storage.saveTokens(Self.storedTokens, for: Self.orgId)
        let config = try Self.makeConfiguration()
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: RefreshStubURLProtocol.makeSession(),
            configurationProvider: { _ in config }
        )
        return (service, storage)
    }

    /// Registers a session-expiration recorder on the service.
    private func recordExpirations(on service: OAuth2AuthService) async -> ExpirationRecorder {
        let recorder = ExpirationRecorder()
        await service.setSessionExpirationHandler { orgId in
            await recorder.record(orgId)
        }
        return recorder
    }

    // MARK: - Happy path

    func test_refresh_success_persistsAndReturnsNewTokens() async throws {
        RefreshStubURLProtocol.handler = { req in
            Self.response(
                url: req.url!,
                status: 200,
                body:
                #"{"access_token":"access-new","refresh_token":"refresh-new","expires_in":3600,"token_type":"Bearer"}"#
            )
        }
        let (service, storage) = try await makeService()

        let tokens = try await service.refresh(for: Self.orgId)

        XCTAssertEqual(tokens.accessToken, "access-new")
        XCTAssertEqual(tokens.refreshToken, "refresh-new")
        let stored = try await storage.loadTokens(for: Self.orgId)
        XCTAssertEqual(stored?.accessToken, "access-new")
        XCTAssertEqual(stored?.sub, "user-123", "sub claim must survive the refresh")
    }

    // MARK: - Dead grant: RFC 6749 shape

    func test_refresh_invalidGrant400_clearsTokensAndSignalsExpiry() async throws {
        RefreshStubURLProtocol.handler = { req in
            Self.response(url: req.url!, status: 400, body: #"{"error":"invalid_grant"}"#)
        }
        let (service, storage) = try await makeService()
        let recorder = await recordExpirations(on: service)

        await XCTAssertThrowsAuthError(.invalidGrant) {
            _ = try await service.refresh(for: Self.orgId)
        }

        let stored = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNil(stored, "Dead grant must clear the stored tokens")
        let expired = await recorder.orgIds
        XCTAssertEqual(expired, [Self.orgId])
    }

    // MARK: - Refused app access

    /// The plugin refuses a blocked person with the answer of a removed
    /// device plus the reason: the app is told the reason, not an expiry.
    func test_refresh_refusedAppAccess_signalsTheReason() async throws {
        for (code, refusal) in [
            ("app-connect-access-blocked", AccessRefusal.blocked), ("app-connect-access-privileged", .privileged)
        ] {
            RefreshStubURLProtocol.handler = { req in
                Self.response(
                    url: req.url!,
                    status: 401,
                    body: """
                    {"error":"invalid_request","error_description":"The refresh token is invalid.",\
                    "app_connect_code":"\(code)"}
                    """
                )
            }
            let (service, storage) = try await makeService()
            let expirations = await recordExpirations(on: service)
            let refusals = ExpirationRecorder()
            await service.setAccessRefusedHandler { orgId, reason, epoch in
                XCTAssertTrue(SessionEpoch.shared.isCurrent(epoch))
                await refusals.record("\(orgId):\(reason.rawValue)")
            }

            await XCTAssertThrowsAuthError(.accessRefused(refusal)) {
                _ = try await service.refresh(for: Self.orgId)
            }

            let reported = await refusals.orgIds
            XCTAssertEqual(reported, ["\(Self.orgId):\(refusal.rawValue)"])
            let expired = await expirations.orgIds
            XCTAssertEqual(expired, [])
            let stored = try await storage.loadTokens(for: Self.orgId)
            XCTAssertNotNil(stored, "the teardown removes the tokens, not the refresh")
        }
    }

    /// An older plugin, a removed device, or a reason this version does not
    /// know: the session has expired.
    func test_refresh_withoutAKnownReason_isAnExpiry() async throws {
        for member in ["", #","app_connect_code":"app-connect-new-reason""#] {
            RefreshStubURLProtocol.handler = { req in
                Self.response(
                    url: req.url!,
                    status: 401,
                    body: #"{"error":"invalid_request","error_description":"The refresh token is invalid."\#(member)}"#
                )
            }
            let (service, _) = try await makeService()
            let recorder = await recordExpirations(on: service)
            await XCTAssertThrowsAuthError(.invalidGrant) {
                _ = try await service.refresh(for: Self.orgId)
            }
            let expired = await recorder.orgIds
            XCTAssertEqual(expired, [Self.orgId])
        }
    }

    // MARK: - Dead grant: Stud.IP 6.2 HTML-500 shape

    func test_refresh_html500NamingInvalidRefreshToken_isTreatedAsDeadGrant() async throws {
        // Production shape of `templates/unhandled_exception.php`: the
        // exception message sits in the message box details.
        RefreshStubURLProtocol.handler = { req in
            Self.response(
                url: req.url!,
                status: 500,
                body: """
                <!DOCTYPE html><html><body><div class="messagebox messagebox_exception">
                Fehler! Bitte wenden Sie sich an Ihren Systemadministrator.
                <div class="messagebox_details"><ul><li>The refresh token is invalid.</li></ul></div>
                </div></body></html>
                """
            )
        }
        let (service, storage) = try await makeService()
        let recorder = await recordExpirations(on: service)

        await XCTAssertThrowsAuthError(.invalidGrant) {
            _ = try await service.refresh(for: Self.orgId)
        }

        let stored = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNil(stored, "HTML-500 dead grant must clear the stored tokens")
        let expired = await recorder.orgIds
        XCTAssertEqual(expired, [Self.orgId])
    }

    func test_refresh_bareHtml500_keepsTokens() async throws {
        // Maintenance page, PHP fatal or proxy error: no OAuth message, so
        // the session must survive – otherwise one outage signs everybody out.
        RefreshStubURLProtocol.handler = { req in
            Self.response(
                url: req.url!,
                status: 500,
                body: "<!DOCTYPE html><html><body><h1>Wartungsarbeiten</h1></body></html>"
            )
        }
        let (service, storage) = try await makeService()
        let recorder = await recordExpirations(on: service)

        do {
            _ = try await service.refresh(for: Self.orgId)
            XCTFail("refresh must throw on HTTP 500")
        } catch let error as AuthError {
            guard case let .authorizationFailed(status, _) = error else {
                return XCTFail("Expected authorizationFailed, got \(error)")
            }
            XCTAssertEqual(status, 500)
        }

        let stored = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNotNil(stored, "A bare HTML 500 is an outage, not a dead grant – keep tokens")
        let expired = await recorder.orgIds
        XCTAssertTrue(expired.isEmpty)
    }

    /// The classification against what Stud.IP really sends – recorded
    /// from an instance, not written by hand.
    func test_isDeadGrantResponse_recordedStudIpErrorPages() throws {
        for name in ["token-invalid-refresh-token", "token-invalid-client"] {
            let url = try XCTUnwrap(
                Bundle.module.url(forResource: name, withExtension: "html", subdirectory: "ServerResponses"),
                "fixture \(name).html missing"
            )
            let body = try Data(contentsOf: url)
            XCTAssertTrue(OAuth2AuthService.isDeadGrantResponse(status: 500, body: body), name)
            XCTAssertFalse(OAuth2AuthService.isDeadGrantResponse(status: 503, body: body), name)
        }
    }

    func test_isDeadGrantResponse_classification() {
        func dead(_ status: Int, _ body: String) -> Bool {
            OAuth2AuthService.isDeadGrantResponse(status: status, body: Data(body.utf8))
        }
        XCTAssertTrue(dead(400, #"{"error":"invalid_grant"}"#))
        XCTAssertTrue(dead(401, #"{"error":"invalid_client"}"#))
        XCTAssertTrue(dead(500, "<li>Client authentication failed</li>"))
        XCTAssertTrue(dead(500, "Houston … OAuthServerException::invalidRefreshToken"))
        XCTAssertFalse(dead(500, "Houston … OAuthServerException::serverError: unexpected condition"))
        XCTAssertFalse(dead(400, #"{"error":"invalid_request"}"#))
        XCTAssertFalse(dead(502, "<html>Bad Gateway</html>"))
        XCTAssertFalse(dead(503, "The refresh token is invalid."))
        XCTAssertFalse(dead(500, ""))
    }

    func test_refresh_json500_isNotTreatedAsDeadGrant() async throws {
        RefreshStubURLProtocol.handler = { req in
            Self.response(url: req.url!, status: 500, body: #"{"error":"server_error"}"#)
        }
        let (service, storage) = try await makeService()
        let recorder = await recordExpirations(on: service)

        do {
            _ = try await service.refresh(for: Self.orgId)
            XCTFail("refresh must throw on HTTP 500")
        } catch let error as AuthError {
            guard case let .authorizationFailed(status, _) = error else {
                return XCTFail("Expected authorizationFailed, got \(error)")
            }
            XCTAssertEqual(status, 500)
        }

        let stored = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNotNil(stored, "A JSON 500 is a server bug, not a dead grant – keep tokens")
        let expired = await recorder.orgIds
        XCTAssertTrue(expired.isEmpty)
    }

    // MARK: - Session ended while the refresh ran

    /// Logout while the token request is on the wire: the answer arrives
    /// afterwards and must not bring the signed-out session back.
    func test_logoutDuringRefresh_leavesNoTokens() async throws {
        let arrived = DispatchSemaphore(value: 0)
        let gate = DispatchSemaphore(value: 0)
        RefreshStubURLProtocol.handler = { req in
            arrived.signal()
            gate.wait()
            return Self.response(
                url: req.url!,
                status: 200,
                body: #"{"access_token":"access-new","refresh_token":"refresh-new","expires_in":3600}"#
            )
        }
        let (service, storage) = try await makeService()

        let refresh = Task { try await service.refresh(for: Self.orgId) }
        await Self.wait(for: arrived)
        try await service.logout(for: Self.orgId)
        gate.signal()

        let result = await refresh.result
        XCTAssertThrowsError(try result.get(), "a refresh that outlived its session must fail")
        let stored = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNil(stored, "the late answer must not restore the signed-out session")
    }

    /// Waits on a semaphore without blocking the cooperative pool.
    private static func wait(for semaphore: DispatchSemaphore) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                semaphore.wait()
                continuation.resume()
            }
        }
    }

    // MARK: - Transient failure keeps the session

    func test_refresh_networkError_keepsTokensAndStaysSilent() async throws {
        RefreshStubURLProtocol.handler = nil // stub fails the request
        let (service, storage) = try await makeService()
        let recorder = await recordExpirations(on: service)

        await XCTAssertThrowsAuthError(.networkUnavailable) {
            _ = try await service.refresh(for: Self.orgId)
        }

        let stored = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNotNil(stored, "Transient failure must keep the stored tokens")
        let expired = await recorder.orgIds
        XCTAssertTrue(expired.isEmpty)
    }

    // MARK: - Missing refresh token is a dead session too

    func test_refresh_missingRefreshToken_clearsTokensAndSignalsExpiry() async throws {
        let storage = InMemoryTokenStorage()
        let accessOnly = OAuth2Tokens(
            accessToken: "access-old",
            refreshToken: nil,
            expiresAt: Date(timeIntervalSinceNow: -60),
            scope: ["openid"],
            tokenType: "Bearer",
            sub: "user-123"
        )
        try await storage.saveTokens(accessOnly, for: Self.orgId)
        let config = try Self.makeConfiguration()
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: RefreshStubURLProtocol.makeSession(),
            configurationProvider: { _ in config }
        )
        let recorder = await recordExpirations(on: service)

        await XCTAssertThrowsAuthError(.invalidGrant) {
            _ = try await service.refresh(for: Self.orgId)
        }

        let stored = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNil(stored)
        let expired = await recorder.orgIds
        XCTAssertEqual(expired, [Self.orgId])
    }

    // MARK: - Helpers

    private static func makeConfiguration() throws -> OAuth2Configuration {
        try OAuth2Configuration(
            organizationId: self.orgId,
            authorizeUrl: URL(string: "https://example.org/oauth2/authorize")!,
            tokenUrl: self.tokenUrl,
            clientId: "test-client",
            redirectUri: URL(string: "de.studapp2.open:/oauth2/callback")!
        )
    }

    private static func response(url: URL, status: Int, body: String) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": status == 200 ? "application/json" : "text/html"]
        )!
        return (response, Data(body.utf8))
    }
}

/// Records the org IDs delivered to the session-expiration handler.
private actor ExpirationRecorder {
    private(set) var orgIds: [String] = []

    func record(_ orgId: String) {
        self.orgIds.append(orgId)
    }
}

/// Asserts that the async body throws exactly the given `AuthError`.
private func XCTAssertThrowsAuthError(
    _ expected: AuthError,
    file: StaticString = #filePath,
    line: UInt = #line,
    _ body: () async throws -> Void
) async {
    do {
        try await body()
        XCTFail("Expected AuthError.\(expected) to be thrown", file: file, line: line)
    } catch let error as AuthError {
        XCTAssertEqual(error, expected, file: file, line: line)
    } catch {
        XCTFail("Expected AuthError, got \(error)", file: file, line: line)
    }
}

// MARK: - Inline URLProtocol stub

private final class RefreshStubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (HTTPURLResponse, Data))?

    static func reset() {
        self.handler = nil
    }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RefreshStubURLProtocol.self]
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
