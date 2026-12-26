//
//  OAuth2AuthServiceRevocationTests.swift
//  StudIpPlatform / Tests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tokens the app receives but does not keep, or replaces, stay valid on the
//  server until somebody revokes them there.
//

import StudIpCore
@testable import StudIpPlatform
import XCTest

final class OAuth2AuthServiceRevocationTests: XCTestCase {
    private static let orgId = "test-org"

    override func tearDown() {
        TokenSiteStub.reset()
        FreshSignIn.clear()
        UserDefaults.standard.removeObject(forKey: UnfinishedSignIn.key)
        super.tearDown()
    }

    func test_signInCancelledDuringTheExchange_isRevoked() async throws {
        let revoked = self.expectRevocation(of: "refresh-new")
        let browser = GatedBrowserSession(tokens: Self.tokens("refresh-new"))
        let storage = InMemoryTokenStorage()
        let service = try Self.makeService(storage: storage, browser: browser)
        let organization = try Self.makeOrganization()

        let signIn = Task { try await service.authorize(organization: organization) }
        await browser.waitUntilCalled()
        signIn.cancel()
        await browser.finish()

        let result = await signIn.result
        XCTAssertThrowsError(try result.get())
        await self.fulfillment(of: [revoked], timeout: 5)
        let stored = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNil(stored)
    }

    /// The flow itself ends with the cancellation; the exchange already on
    /// the wire still brings valid tokens.
    func test_tokensArrivingAfterTheCancelledFlow_areRevoked() async throws {
        let revoked = self.expectRevocation(of: "refresh-late")
        let service = try Self.makeService(
            storage: InMemoryTokenStorage(),
            browser: LateTokensSession(tokens: Self.tokens("refresh-late"))
        )
        let organization = try Self.makeOrganization()

        let result = await Task { try await service.authorize(organization: organization) }.result

        XCTAssertThrowsError(try result.get())
        await self.fulfillment(of: [revoked], timeout: 5)
    }

    func test_flowEndedByCancellation_handsLateTokensToDiscard() async throws {
        let late = Self.tokens("refresh-late")
        let discarded = self.expectation(description: "tokens discarded")
        let box = ContinuationBox { tokens in
            XCTAssertEqual(tokens, late)
            discarded.fulfill()
        }
        let result = await Task {
            try await withCheckedThrowingContinuation { continuation in
                box.attach(continuation)
                box.resume(throwing: AuthError.userCancelled)
                box.resume(returning: late)
            }
        }.result

        XCTAssertThrowsError(try result.get())
        await self.fulfillment(of: [discarded], timeout: 5)
    }

    func test_signInThatCannotBeStored_isRevoked() async throws {
        let revoked = self.expectRevocation(of: "refresh-new")
        let browser = GatedBrowserSession(tokens: Self.tokens("refresh-new"))
        await browser.finish()
        let service = try Self.makeService(storage: FailingTokenStorage(), browser: browser)

        let organization = try Self.makeOrganization()
        let result = await Task { try await service.authorize(organization: organization) }.result

        XCTAssertThrowsError(try result.get())
        await self.fulfillment(of: [revoked], timeout: 5)
    }

    func test_signInOverStoredTokens_revokesTheReplacedOnesOnly() async throws {
        let revoked = self.expectRevocation(of: "refresh-old")
        let browser = GatedBrowserSession(tokens: Self.tokens("refresh-new"))
        await browser.finish()
        let storage = InMemoryTokenStorage()
        try await storage.saveTokens(Self.tokens("refresh-old"), for: Self.orgId)
        let service = try Self.makeService(storage: storage, browser: browser)

        _ = try await service.authorize(organization: Self.makeOrganization())

        await self.fulfillment(of: [revoked], timeout: 5)
        let stored = try await storage.loadTokens(for: Self.orgId)
        XCTAssertEqual(stored?.refreshToken, "refresh-new")
    }

    /// A Keychain that refuses the deletion must not leave a working token.
    func test_signOutThatCannotDelete_revokesAndReportsTheFailure() async throws {
        let revoked = self.expectRevocation(of: "refresh-kept")
        let service = try Self.makeService(storage: UndeletableTokenStorage(tokens: Self.tokens("refresh-kept")))

        let result = await Task { try await service.logout(for: Self.orgId) }.result

        XCTAssertThrowsError(try result.get())
        await self.fulfillment(of: [revoked], timeout: 5)
    }

    /// The sign-out revokes the token it finds; the one the server issued
    /// meanwhile arrives afterwards.
    func test_refreshAnsweredAfterSignOut_isRevoked() async throws {
        let revoked = self.expectRevocation(of: "refresh-new")
        let arrived = self.expectation(description: "refresh request")
        let gate = DispatchSemaphore(value: 0)
        TokenSiteStub.onRefresh = {
            arrived.fulfill()
            gate.wait()
        }
        let storage = InMemoryTokenStorage()
        try await storage.saveTokens(Self.tokens("refresh-old"), for: Self.orgId)
        let service = try Self.makeService(storage: storage)

        let refresh = Task { try await service.refresh(for: Self.orgId) }
        await self.fulfillment(of: [arrived], timeout: 5)
        try await service.logout(for: Self.orgId)
        gate.signal()

        let result = await refresh.result
        XCTAssertThrowsError(try result.get())
        await self.fulfillment(of: [revoked], timeout: 5)
    }

    // MARK: - Unfinished sign-in

    /// The app is quit before the session is stored: the site is all the
    /// next launch has to find the tokens by.
    func test_signIn_namesItsSite_untilTheTokensAreDeleted() async throws {
        let revoked = self.expectRevocation(of: "refresh-new")
        let browser = GatedBrowserSession(tokens: Self.tokens("refresh-new"))
        await browser.finish()
        let storage = InMemoryTokenStorage()
        _ = try await Self.makeService(storage: storage, browser: browser)
            .authorize(organization: Self.makeOrganization())
        let site = try XCTUnwrap(UnfinishedSignIn.organizations().first)
        XCTAssertEqual(site, try Self.makeOrganization())

        try await Self.makeService(storage: storage).logout(organization: site)

        await self.fulfillment(of: [revoked], timeout: 5)
        let stored = try await storage.loadTokens(for: Self.orgId)
        XCTAssertNil(stored)
        XCTAssertEqual(UnfinishedSignIn.organizations(), [])
    }

    func test_signOutOfAnotherSite_keepsTheUnfinishedOne() async throws {
        let browser = GatedBrowserSession(tokens: Self.tokens("refresh-new"))
        await browser.finish()
        let service = try Self.makeService(storage: InMemoryTokenStorage(), browser: browser)
        _ = try await service.authorize(organization: Self.makeOrganization())

        try await service.logout(for: "another-org")

        XCTAssertEqual(UnfinishedSignIn.organizations().map(\.id), [Self.orgId])
    }

    /// A second sign-in starts while the first one is still being dropped.
    func test_signInToAnotherSite_keepsTheFirstOneNamed() throws {
        let defaults = try self.makeDefaults()
        let first = try Self.makeOrganization()
        let second = try Self.makeOrganization(id: "second-org")

        UnfinishedSignIn.begin(first, defaults: defaults)
        UnfinishedSignIn.begin(second, defaults: defaults)
        UnfinishedSignIn.finish(orgId: second.id, defaults: defaults)

        XCTAssertEqual(UnfinishedSignIn.organizations(defaults: defaults), [first])
    }

    func test_secondSignInToTheSameSite_isNamedOnce() throws {
        let defaults = try self.makeDefaults()
        let site = try Self.makeOrganization()

        UnfinishedSignIn.begin(site, defaults: defaults)
        UnfinishedSignIn.begin(site, defaults: defaults)

        XCTAssertEqual(UnfinishedSignIn.organizations(defaults: defaults), [site])
    }

    func test_singleSiteOfAnEarlierVersion_isRead() throws {
        let defaults = try self.makeDefaults()
        let site = try Self.makeOrganization()
        try defaults.set(JSONEncoder().encode(site), forKey: UnfinishedSignIn.key)

        XCTAssertEqual(UnfinishedSignIn.organizations(defaults: defaults), [site])
    }

    // MARK: - Helpers

    private func makeDefaults() throws -> UserDefaults {
        let name = "unfinished-sign-in-\(UUID().uuidString)"
        self.addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    /// Fulfilled once `token` is revoked. A revocation of the token that has
    /// to stay fails the test.
    private func expectRevocation(of token: String) -> XCTestExpectation {
        let revoked = self.expectation(description: "\(token) revoked")
        let isSignOutTest = self.name.contains("AfterSignOut")
        TokenSiteStub.onRevoke = { body in
            if body.contains("token=\(token)&") {
                revoked.fulfill()
            } else if isSignOutTest == false {
                XCTFail("unexpected revocation: \(body)")
            }
        }
        return revoked
    }

    private static func tokens(_ refreshToken: String) -> OAuth2Tokens {
        OAuth2Tokens(
            accessToken: "access",
            refreshToken: refreshToken,
            expiresAt: Date(timeIntervalSinceNow: 3_600),
            scope: ["api"]
        )
    }

    private static func makeService(
        storage: any TokenStorage,
        browser: (any BrowserAuthSession)? = nil
    ) throws -> OAuth2AuthService {
        let config = try OAuth2Configuration(organization: self.makeOrganization())
        return OAuth2AuthService(
            storage: storage,
            urlSession: TokenSiteStub.makeSession(),
            browserSession: browser,
            configurationProvider: { _ in config }
        )
    }

    private static func makeOrganization(id: String = orgId) throws -> Organization {
        let site = "https://studip.example.org"
        return try Organization(
            id: id,
            title: "Universität Musterstadt",
            shortTitle: "UMS",
            jsonApiBaseUrl: XCTUnwrap(URL(string: "\(site)/jsonapi.php/v1/")),
            oauth2AuthorizeUrl: XCTUnwrap(URL(string: "\(site)/dispatch.php/api/oauth2/authorize")),
            oauth2TokenUrl: XCTUnwrap(URL(string: "\(site)/jsonapi.php/v1/app-connect/token")),
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.2",
            features: [],
            oauth2RevocationUrl: XCTUnwrap(URL(string: "\(site)/jsonapi.php/v1/app-connect/revoke"))
        )
    }
}

// MARK: - Test doubles

/// A flow cancelled while its code exchange was on the wire.
private struct LateTokensSession: BrowserAuthSession {
    let tokens: OAuth2Tokens

    func authorize(configuration _: OAuth2Configuration, scopes _: [String]) async throws -> OAuth2Tokens {
        throw AuthError.userCancelled
    }

    func authorize(
        configuration _: OAuth2Configuration,
        scopes _: [String],
        tokenParameters _: @escaping TokenParameters,
        discard: @escaping DiscardTokens
    ) async throws -> OAuth2Tokens {
        discard(self.tokens)
        throw AuthError.userCancelled
    }
}

/// A browser flow that ends when the test says so and ignores cancellation,
/// like a code exchange that is already on the wire.
private actor GatedBrowserSession: BrowserAuthSession {
    private let tokens: OAuth2Tokens
    private var isCalled = false
    private var isFinished = false

    init(tokens: OAuth2Tokens) {
        self.tokens = tokens
    }

    func authorize(configuration _: OAuth2Configuration, scopes _: [String]) async throws -> OAuth2Tokens {
        self.isCalled = true
        while self.isFinished == false {
            await Task.yield()
        }
        return self.tokens
    }

    func waitUntilCalled() async {
        while self.isCalled == false {
            await Task.yield()
        }
    }

    func finish() {
        self.isFinished = true
    }
}

private struct FailingTokenStorage: TokenStorage {
    struct Failure: Error {}

    func saveTokens(_: OAuth2Tokens, for _: String) async throws {
        throw Failure()
    }

    func loadTokens(for _: String) async throws -> OAuth2Tokens? {
        nil
    }

    func deleteTokens(for _: String) async throws {}
}

private struct UndeletableTokenStorage: TokenStorage {
    let tokens: OAuth2Tokens

    func saveTokens(_: OAuth2Tokens, for _: String) async throws {}

    func loadTokens(for _: String) async throws -> OAuth2Tokens? {
        self.tokens
    }

    func deleteTokens(for _: String) async throws {
        throw CocoaError(.fileWriteNoPermission)
    }
}

/// The token and the revocation endpoint of a site.
private final class TokenSiteStub: URLProtocol {
    nonisolated(unsafe) static var onRefresh: (@Sendable () -> Void)?
    nonisolated(unsafe) static var onRevoke: (@Sendable (String) -> Void)?

    static func reset() {
        self.onRefresh = nil
        self.onRevoke = nil
    }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TokenSiteStub.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = self.request.url, let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil
        ) else { return }
        var answer = Data()
        if url.lastPathComponent == "revoke" {
            Self.onRevoke?(Self.body(of: self.request))
        } else {
            Self.onRefresh?()
            answer = Data(#"{"access_token":"access-new","refresh_token":"refresh-new","expires_in":3600}"#.utf8)
        }
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: answer)
        self.client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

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
}
