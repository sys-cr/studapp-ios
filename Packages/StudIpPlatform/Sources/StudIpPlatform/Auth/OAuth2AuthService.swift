//
//  OAuth2AuthService.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Production implementation of AuthService.
//
//  Capabilities:
//    refresh        URLSession POST to the token endpoint
//    currentTokens  read-through to the injected `TokenStorage`
//    logout         best-effort revoke + storage clear
//    authorize      browser flow via the injected BrowserAuthSession
//
//  Constraints:
//     TLS 1.2 minimum, TLS 1.3 preferred (`URLSession.studAppHardened`; ATS strict)
//     PKCE-S256 – enforced by the concrete BrowserAuthSession
//                (e.g. AppAuthBrowserSession)
//     Token storage via injected `TokenStorage`
//     Refresh serialization via `TokenRefreshCoordinator`
//

import Foundation
import OSLog
import StudIpCore

/// Production implementation of AuthService.
///
/// Composition instead of inheritance: receives its collaborators via init
/// injection so tests can pass in-memory storage and mock URLSessions.
public actor OAuth2AuthService: AuthService {
    private let storage: any TokenStorage
    private let coordinator: TokenRefreshCoordinator
    private let urlSession: URLSession
    private let browserSession: (any BrowserAuthSession)?
    private let configurationProvider: @Sendable (String) async throws -> OAuth2Configuration
    /// The app's version, announced to the token endpoint.
    private let appVersion: String?
    private var sessionExpirationHandler: SessionExpirationHandler?
    private var accessRefusedHandler: AccessRefusedHandler?
    /// Session generation per org. Logout and a new sign-in bump it; a
    /// refresh that started under an older generation must not write its
    /// result – neither tokens after a logout nor the previous account's
    /// tokens over a new sign-in.
    private var generations: [String: Int] = [:]
    /// Tail of the token-write queue: refresh results, sign-in and logout
    /// reach the storage strictly in the order they were issued, so a check
    /// of the generation cannot be overtaken by a write issued after it.
    private var lastWrite: Task<Void, Never> = Task {}

    private static let logger = Logger(subsystem: "de.studapp2.open", category: "auth")

    /// - Parameters:
    ///   - storage: Persistence layer for tokens (typically `KeychainTokenStorage`).
    ///   - coordinator: Refresh-lock mechanism.
    ///   - urlSession: HTTP client. Defaults to `.shared`.
    ///   - browserSession: Bridge to the browser auth flow (typically
    ///       AppAuthBrowserSession). `nil` disables authorize –
    ///       e.g. in tests that only verify refresh.
    ///   - configurationProvider: Returns the OAuth2Configuration for a
    ///       given `orgId`. Usually: pulls the org from the
    ///       OrgDirectoryClient and maps it via
    ///       OAuth2Configuration/init(organization:).
    ///   - appVersion: The app's version, announced with every request to
    ///       the token endpoint; `nil` leaves it out.
    public init(
        storage: any TokenStorage,
        coordinator: TokenRefreshCoordinator = TokenRefreshCoordinator(),
        urlSession: URLSession = .studAppHardened,
        browserSession: (any BrowserAuthSession)? = nil,
        appVersion: String? = nil,
        configurationProvider: @Sendable @escaping (String) async throws -> OAuth2Configuration
    ) {
        self.storage = storage
        self.coordinator = coordinator
        self.urlSession = urlSession
        self.browserSession = browserSession
        self.appVersion = appVersion
        self.configurationProvider = configurationProvider
    }

    // MARK: - AuthService

    /// Runs the interactive browser login for the organization and stores the resulting tokens.
    public func authorize(organization: Organization) async throws -> OAuth2Tokens {
        guard let browserSession else {
            throw AuthError.notImplementedYet(
                reason: "OAuth2AuthService was initialised without a BrowserAuthSession – " +
                    "this is typically used in refresh-only tests."
            )
        }

        // The organisation being connected is not stored yet, so its
        // configuration comes from the record itself (built from the
        // discovery), not from the provider.
        let config = try OAuth2Configuration(organization: organization)
        // Scopes come from the domain model (Organization), not from the
        // OAuth2Configuration – the configuration only encapsulates the static
        // endpoints + ClientId + RedirectURI.
        let tokens = try await browserSession.authorize(
            configuration: config,
            scopes: organization.oauth2Scopes
        )
        // The user cancelled while the code exchange was still running: a
        // sign-in nobody waits for any more must not leave tokens behind.
        guard Task.isCancelled == false else { throw AuthError.userCancelled }
        try await self.storeSignIn(tokens, for: organization.id)
        return tokens
    }

    /// Redeems a pairing code at the organisation's token endpoint and
    /// stores the tokens. The code is sent once and not kept.
    public func redeemPairingCode(
        _ code: PairingCode,
        for organization: Organization,
        device: DeviceIdentity
    ) async throws -> PairingResult {
        var request = PairingGrant.request(code: code, organization: organization, device: device)
        request.announceAppVersion(self.appVersion)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await self.urlSession.data(for: request)
        } catch {
            throw PairingError.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw PairingError.unreachable }
        guard (200 ..< 300).contains(http.statusCode) else {
            let reason = PairingGrant.error(status: http.statusCode, body: data)
            Self.logger.info("Pairing refused: \(String(describing: reason), privacy: .public)")
            throw reason
        }
        let tokens: OAuth2Tokens
        do {
            tokens = try Self.parseTokenResponse(data, fallbackRefreshToken: nil, sub: nil)
        } catch {
            throw PairingError.unreachable
        }
        guard Task.isCancelled == false else { throw AuthError.userCancelled }
        try await self.storeSignIn(tokens, for: organization.id)
        return PairingResult(tokens: tokens, confirmedNoticeVersion: PairingGrant.confirmedNoticeVersion(in: data))
    }

    /// Persists the tokens of a new sign-in – the refresh path uses them
    /// from here on. A refresh of the previous session still in flight is
    /// outdated now.
    private func storeSignIn(_ tokens: OAuth2Tokens, for orgId: String) async throws {
        self.generations[orgId, default: 0] += 1
        let storage = self.storage
        try await self.serializedWrite { try await storage.saveTokens(tokens, for: orgId) }
        FreshSignIn.clear()
    }

    /// Refreshes the tokens for `orgId` via the refresh token and persists the result.
    public func refresh(for orgId: String) async throws -> OAuth2Tokens {
        let config = try await configurationProvider(orgId)
        let storage = self.storage // capture for Sendable closure
        let urlSession = self.urlSession
        let generation = self.generations[orgId, default: 0]
        let epoch = SessionEpoch.shared.current
        let appVersion = self.appVersion

        do {
            return try await self.coordinator.refresh(orgId: orgId) {
                // Fetch current tokens
                guard let current = try await storage.loadTokens(for: orgId) else {
                    throw AuthError.notAuthenticated
                }
                guard let refreshToken = current.refreshToken else {
                    throw AuthError.invalidGrant
                }

                // POST to the token endpoint
                let newTokens = try await Self.performRefresh(
                    refreshToken: refreshToken,
                    config: config,
                    appVersion: appVersion,
                    using: urlSession,
                    preservingSubFrom: current
                )

                // Persist – unless the session ended while the request ran.
                try await self.persistRefreshed(newTokens, for: orgId, generation: generation)
                return newTokens
            }
        } catch AuthError.invalidGrant {
            // A dead grant of a session that has ended since concerns nobody
            // any more; acting on it would delete the next account's tokens.
            guard self.generations[orgId, default: 0] == generation else { throw AuthError.notAuthenticated }
            // Dead grant – no retry can recover this session. Drop the
            // tokens and notify the app layer so it tears the session down
            // instead of serving stale cache behind silent 401s.
            try? await storage.deleteTokens(for: orgId)
            Self.logger.warning("Token refresh rejected as dead grant – tokens cleared, signalling session expiry.")
            if let handler = self.sessionExpirationHandler {
                await handler(orgId)
            }
            throw AuthError.invalidGrant
        } catch let AuthError.accessRefused(reason) {
            guard self.generations[orgId, default: 0] == generation else { throw AuthError.notAuthenticated }
            // The tokens stay for the teardown to remove: if the app is quit
            // before, the next start asks again and learns the reason, where
            // missing tokens would read as a removed device.
            Self.logger.warning("Token refresh refused: \(reason.rawValue, privacy: .public) – signalling the refusal.")
            await self.reportAccessRefused(orgId: orgId, reason: reason, epoch: epoch)
            throw AuthError.accessRefused(reason)
        }
    }

    /// Stores refreshed tokens if the session they belong to is still the
    /// current one. Actor-isolated: the check and the enqueued write happen
    /// before a logout can bump the generation, and the storage serialises
    /// that logout's delete behind this write.
    private func persistRefreshed(_ tokens: OAuth2Tokens, for orgId: String, generation: Int) async throws {
        let storage = self.storage
        try await self.serializedWrite {
            // Checked when the write is due, not when it was queued: a logout
            // or sign-in queued before has already run by then.
            guard await self.generation(of: orgId) == generation else {
                Self.logger.info("Token refresh finished after the session ended – result discarded.")
                throw AuthError.notAuthenticated
            }
            try await storage.saveTokens(tokens, for: orgId)
        }
    }

    private func generation(of orgId: String) -> Int {
        self.generations[orgId, default: 0]
    }

    /// Runs `write` after every write issued before it has finished.
    private func serializedWrite(_ write: @Sendable @escaping () async throws -> Void) async throws {
        let previous = self.lastWrite
        let task = Task {
            await previous.value
            try await write()
        }
        self.lastWrite = Task { _ = try? await task.value }
        try await task.value
    }

    /// Sets the handler invoked when the session can no longer be refreshed.
    public func setSessionExpirationHandler(_ handler: SessionExpirationHandler?) {
        self.sessionExpirationHandler = handler
    }

    /// Sets the handler invoked when the plugin refuses the person's app
    /// access outright (block or privileged).
    public func setAccessRefusedHandler(_ handler: AccessRefusedHandler?) {
        self.accessRefusedHandler = handler
    }

    /// Invokes the access-refused handler, if one is registered.
    public func reportAccessRefused(orgId: String, reason: AccessRefusal, epoch: SessionEpoch.Token) async {
        await self.accessRefusedHandler?(orgId, reason, epoch)
    }

    /// Returns the currently stored tokens for `orgId`, if any.
    public func currentTokens(for orgId: String) async throws -> OAuth2Tokens? {
        try await self.storage.loadTokens(for: orgId)
    }

    /// Clears the stored tokens and, where the organisation supports it,
    /// revokes the refresh token server-side afterwards.
    ///
    /// The clear comes first and is the only part the caller waits for:
    /// the revoke needs the organisation's configuration, which the app
    /// fetches from the directory over HTTP, and sign-out must not sit on
    /// a network request. Stud.IP's core has no revocation endpoint; the
    /// app-connect plugin announces one in the discovery, and the revoke
    /// runs only where a site's discovery carries it.
    public func logout(for orgId: String) async throws {
        // First, before any suspension point: a refresh in flight must find
        // its session ended when it comes back.
        self.generations[orgId, default: 0] += 1
        FreshSignIn.require()
        let storage = self.storage
        let refreshToken = try? await storage.loadTokens(for: orgId)?.refreshToken
        try await self.serializedWrite { try await storage.deleteTokens(for: orgId) }
        guard let refreshToken else { return }
        let configurationProvider = self.configurationProvider
        let urlSession = self.urlSession
        let appVersion = self.appVersion
        // Utility, not background: the system may hold background work back
        // until the app is suspended, and the token would stay valid.
        Task.detached(priority: .utility) {
            guard
                let config = try? await configurationProvider(orgId),
                let revocationUrl = config.revocationUrl
            else { return }
            await Self.bestEffortRevoke(
                refreshToken: refreshToken,
                clientId: config.clientId,
                revocationUrl: revocationUrl,
                appVersion: appVersion,
                using: urlSession
            )
        }
    }

    // MARK: - Private

    /// Best-effort RFC 7009 token revoke. Returns silently on any error
    /// (network down, 404 = no endpoint, 5xx = server bug). 3-second
    /// timeout so the logout UI stays responsive on flaky links.
    private static func bestEffortRevoke(
        refreshToken: String,
        clientId: String,
        revocationUrl: URL,
        appVersion: String?,
        using urlSession: URLSession
    ) async {
        var request = URLRequest(url: revocationUrl)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.announceAppVersion(appVersion)
        request.timeoutInterval = 3
        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "token", value: refreshToken),
            URLQueryItem(name: "token_type_hint", value: "refresh_token"),
            URLQueryItem(name: "client_id", value: clientId)
        ]
        request.httpBody = components.query?.data(using: .utf8)
        _ = try? await urlSession.data(for: request)
    }

    /// HTTP POST to the token endpoint with `grant_type=refresh_token`.
    /// Static so the closure body in `refresh(for:)` does not need a `self`
    /// capture (Strict Concurrency `targeted`).
    private static func performRefresh(
        refreshToken: String,
        config: OAuth2Configuration,
        appVersion: String?,
        using urlSession: URLSession,
        preservingSubFrom previous: OAuth2Tokens
    ) async throws -> OAuth2Tokens {
        var request = URLRequest(url: config.tokenUrl)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.announceAppVersion(appVersion)

        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "grant_type", value: "refresh_token"),
            URLQueryItem(name: "refresh_token", value: refreshToken),
            URLQueryItem(name: "client_id", value: config.clientId)
        ]
        request.httpBody = components.query?.data(using: .utf8)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw AuthError.networkUnavailable
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.malformedResponse(reason: "Response ist keine HTTPURLResponse")
        }

        guard (200 ..< 300).contains(httpResponse.statusCode) else {
            // Named only by the plugin's own token endpoint; without the
            // member the answer reads like any other refusal.
            if (400 ..< 500).contains(httpResponse.statusCode), let refusal = AccessRefusal(tokenErrorBody: data) {
                throw AuthError.accessRefused(refusal)
            }
            if Self.isDeadGrantResponse(status: httpResponse.statusCode, body: data) {
                throw AuthError.invalidGrant
            }
            throw AuthError.authorizationFailed(
                status: httpResponse.statusCode,
                body: AuthError.scrubbedBody(String(data: data, encoding: .utf8))
            )
        }

        return try self.parseTokenResponse(data, fallbackRefreshToken: refreshToken, sub: previous.sub)
    }

    /// Markers of league/oauth2-server's grant and client errors. Stud.IP
    /// (6.2 and later) does not catch `OAuthServerException` at the token
    /// endpoint, so the error arrives as its generic HTML 500 page – which
    /// still carries the exception message, in production as in development.
    static let deadGrantMarkers = [
        "refresh token is invalid", // invalidRefreshToken, invalidGrant
        "Client authentication failed", // invalidClient
        "OAuthServerException" // development page with stack trace
    ]

    /// True when a failed token response means the grant is dead and the
    /// session cannot be refreshed any more.
    ///
    /// Only a response that names the OAuth error counts. A bare HTML 500 –
    /// maintenance page, PHP fatal, database outage, reverse proxy – is a
    /// server hiccup: tearing the session down then would sign out every
    /// user of the university at once and wipe their offline data.
    static func isDeadGrantResponse(status: Int, body: Data) -> Bool {
        let text = String(decoding: body, as: UTF8.self)
        switch status {
        case 400, 401:
            // league/oauth2-server reports a revoked or unknown refresh token
            // as `invalid_request` with this description – the answer of the
            // app-connect token endpoint once the device was removed.
            return text.contains("invalid_grant") || text.contains("invalid_client")
                || text.localizedCaseInsensitiveContains("refresh token is invalid")
        case 500:
            return self.deadGrantMarkers.contains { text.localizedCaseInsensitiveContains($0) }
        default:
            return false
        }
    }

    private static func parseTokenResponse(
        _ data: Data,
        fallbackRefreshToken: String?,
        sub: String?
    ) throws -> OAuth2Tokens {
        // Wire format: RFC 6749 §5.1 (access_token, refresh_token, expires_in,
        // token_type, scope). CodingKeys map snake_case wire names to camelCase
        // Swift properties so the lint identifier-name rule stays happy.
        struct TokenResponse: Decodable {
            let accessToken: String
            let refreshToken: String?
            let expiresIn: TimeInterval?
            let tokenType: String?
            let scope: String?

            enum CodingKeys: String, CodingKey {
                case accessToken = "access_token"
                case refreshToken = "refresh_token"
                case expiresIn = "expires_in"
                case tokenType = "token_type"
                case scope
            }
        }

        let parsed: TokenResponse
        do {
            parsed = try JSONDecoder().decode(TokenResponse.self, from: data)
        } catch {
            throw AuthError.malformedResponse(reason: "JSON-Parse fehlgeschlagen: \(error)")
        }

        // Subtract a clock-skew/latency margin so we refresh slightly early
        // rather than racing the wire expiry into an avoidable 401-then-refresh.
        let skewMargin: TimeInterval = 60
        let expiresAt = Date(timeIntervalSinceNow: max(0, (parsed.expiresIn ?? 3_600) - skewMargin))
        let scopes: [String] = parsed.scope?.split(separator: " ").map(String.init) ?? []

        return OAuth2Tokens(
            accessToken: parsed.accessToken,
            refreshToken: parsed.refreshToken ?? fallbackRefreshToken,
            expiresAt: expiresAt,
            scope: scopes,
            tokenType: parsed.tokenType ?? "Bearer",
            sub: sub
        )
    }
}
