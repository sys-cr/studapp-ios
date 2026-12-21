//
//  OAuth2AuthServiceAuthorizeTests.swift
//  StudIpPlatform / Tests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for the `authorize(organization:)` method.
//
//  `authorize` delegates to a BrowserAuthSession, persists the
//  returned tokens, and maps errors through correctly.
//

import StudIpCore
@testable import StudIpPlatform
import XCTest

final class OAuth2AuthServiceAuthorizeTests: XCTestCase {
    // MARK: - Fixtures

    private static let dummyOrg = Organization(
        id: "test-org",
        title: "Testhochschule",
        shortTitle: "TEST",
        jsonApiBaseUrl: URL(string: "https://example.org/jsonapi.php/v1/")!,
        oauth2AuthorizeUrl: URL(string: "https://example.org/oauth2/authorize")!,
        oauth2TokenUrl: URL(string: "https://example.org/oauth2/token")!,
        oauth2ClientId: "test-client",
        oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
        oauth2Scopes: ["openid", "profile", "email"],
        studipVersion: "6.2.0",
        features: ["courses"]
    )

    private static let dummyTokens = OAuth2Tokens(
        accessToken: "access-A",
        refreshToken: "refresh-A",
        expiresAt: Date(timeIntervalSinceNow: 3_600),
        scope: ["openid", "profile", "email"],
        tokenType: "Bearer",
        sub: "user-123"
    )

    /// Builds an `OAuth2AuthService` with in-memory storage and a mock browser session.
    private func makeService(
        browserOutcome: MockBrowserAuthSession.Outcome
    ) -> (service: OAuth2AuthService, storage: InMemoryTokenStorage, browser: MockBrowserAuthSession) {
        let storage = InMemoryTokenStorage()
        let browser = MockBrowserAuthSession(outcome: browserOutcome)
        let service = OAuth2AuthService(
            storage: storage,
            browserSession: browser,
            configurationProvider: { _ in
                try OAuth2Configuration(organization: Self.dummyOrg)
            }
        )
        return (service, storage, browser)
    }

    // MARK: - Fresh sign-in after sign-out

    /// Sign-out asks for a private browser session on the next sign-in, so
    /// the previous person's web session cannot sign the next one in; a
    /// successful sign-in lifts that again.
    func test_signOutRequiresFreshSignIn_signInClearsIt() async throws {
        defer { FreshSignIn.clear() }
        let (service, _, _) = self.makeService(browserOutcome: .success(Self.dummyTokens))

        try await service.logout(for: Self.dummyOrg.id)
        XCTAssertTrue(FreshSignIn.isRequired())

        _ = try await service.authorize(organization: Self.dummyOrg)
        XCTAssertFalse(FreshSignIn.isRequired())
    }

    // MARK: - Happy path

    func test_authorize_returnsBrowserSessionTokens() async throws {
        let (service, _, browser) = self.makeService(browserOutcome: .success(Self.dummyTokens))

        let tokens = try await service.authorize(organization: Self.dummyOrg)

        XCTAssertEqual(tokens.accessToken, Self.dummyTokens.accessToken)
        XCTAssertEqual(tokens.refreshToken, Self.dummyTokens.refreshToken)
        XCTAssertEqual(browser.callCount, 1)
        XCTAssertEqual(browser.lastScopes, ["openid", "profile", "email"])
        XCTAssertEqual(browser.lastConfiguration?.clientId, "test-client")
    }

    func test_authorize_persistsTokensToStorage() async throws {
        let (service, storage, _) = self.makeService(browserOutcome: .success(Self.dummyTokens))

        _ = try await service.authorize(organization: Self.dummyOrg)
        let stored = try await storage.loadTokens(for: Self.dummyOrg.id)

        XCTAssertNotNil(stored, "Tokens must be in storage after authorize()")
        XCTAssertEqual(stored?.accessToken, Self.dummyTokens.accessToken)
    }

    func test_authorize_passesOrgScopesToBrowserSession() async throws {
        let customScopes = ["openid", "profile", "email", "studip:read", "studip:files"]
        let custom = try Organization(
            id: "nord",
            title: "Universität Nordstadt",
            shortTitle: "NORD",
            jsonApiBaseUrl: XCTUnwrap(URL(string: "https://studip.uni-nord.example/jsonapi.php/v1/")),
            oauth2AuthorizeUrl: XCTUnwrap(URL(string: "https://studip.uni-nord.example/oauth2/authorize")),
            oauth2TokenUrl: XCTUnwrap(URL(string: "https://studip.uni-nord.example/oauth2/token")),
            oauth2ClientId: "nord-client",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: customScopes,
            studipVersion: "6.2.0",
            features: ["courses"]
        )

        let storage = InMemoryTokenStorage()
        let browser = MockBrowserAuthSession(outcome: .success(Self.dummyTokens))
        let service = OAuth2AuthService(
            storage: storage,
            browserSession: browser,
            configurationProvider: { _ in try OAuth2Configuration(organization: custom) }
        )

        _ = try await service.authorize(organization: custom)

        XCTAssertEqual(browser.lastScopes, customScopes)
    }

    // MARK: - Error paths

    func test_authorize_userCancelled_doesNotPersist() async throws {
        let (service, storage, _) = self.makeService(browserOutcome: .failure(.userCancelled))

        do {
            _ = try await service.authorize(organization: Self.dummyOrg)
            XCTFail("authorize must throw on user cancel")
        } catch let error as AuthError {
            XCTAssertEqual(error, .userCancelled)
        }

        let stored = try await storage.loadTokens(for: Self.dummyOrg.id)
        XCTAssertNil(stored, "On user cancel nothing must be persisted")
    }

    /// The user cancels while the code exchange is still running. The
    /// browser flow then still delivers tokens – they must not be stored,
    /// or a sign-in nobody waits for leaves orphaned credentials behind.
    func test_authorize_cancelledDuringExchange_storesNothing() async throws {
        let storage = InMemoryTokenStorage()
        let browser = SlowBrowserSession(tokens: Self.dummyTokens)
        let service = OAuth2AuthService(
            storage: storage,
            browserSession: browser,
            configurationProvider: { _ in try OAuth2Configuration(organization: Self.dummyOrg) }
        )

        let signIn = Task { try await service.authorize(organization: Self.dummyOrg) }
        try await Task.sleep(for: .milliseconds(20))
        signIn.cancel()

        do {
            _ = try await signIn.value
            XCTFail("a cancelled sign-in must not succeed")
        } catch let error as AuthError {
            XCTAssertEqual(error, .userCancelled)
        }
        let stored = try await storage.loadTokens(for: Self.dummyOrg.id)
        XCTAssertNil(stored)
    }

    func test_authorize_networkUnavailable_propagates() async throws {
        let (service, _, _) = self.makeService(browserOutcome: .failure(.networkUnavailable))

        do {
            _ = try await service.authorize(organization: Self.dummyOrg)
            XCTFail("authorize must throw on network error")
        } catch let error as AuthError {
            XCTAssertEqual(error, .networkUnavailable)
        }
    }
}

// MARK: - Slow browser

/// Finishes the browser flow only after a delay and ignores cancellation –
/// like the token exchange, which is already on the wire when the user
/// taps cancel.
private final class SlowBrowserSession: BrowserAuthSession, @unchecked Sendable {
    private let tokens: OAuth2Tokens

    init(tokens: OAuth2Tokens) {
        self.tokens = tokens
    }

    func authorize(configuration _: OAuth2Configuration, scopes _: [String]) async throws -> OAuth2Tokens {
        let tokens = self.tokens
        return await Task.detached {
            try? await Task.sleep(for: .milliseconds(150))
            return tokens
        }.value
    }
}

// MARK: - In-memory storage

/// Test storage without keychain dependency – replaces KeychainTokenStorage
/// in unit tests so the simulator keychain is not touched.
actor InMemoryTokenStorage: TokenStorage {
    private var store: [String: OAuth2Tokens] = [:]

    func saveTokens(_ tokens: OAuth2Tokens, for orgId: String) async throws {
        self.store[orgId] = tokens
    }

    func loadTokens(for orgId: String) async throws -> OAuth2Tokens? {
        self.store[orgId]
    }

    func deleteTokens(for orgId: String) async throws {
        self.store[orgId] = nil
    }
}
