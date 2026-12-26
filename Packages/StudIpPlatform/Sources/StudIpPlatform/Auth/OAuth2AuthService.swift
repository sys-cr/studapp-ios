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
    /// The app's proof for sites that ask for one (discovery `attestation`).
    private let attestor: any DeviceAttesting
    /// The device id of each site, forgotten with its sign-in.
    private let deviceIds: (any DeviceIdStore)?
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
    ///   - attestor: The app's proof (App Attest) for sites that ask for
    ///       one; by default none.
    ///   - deviceIds: The device id of each site; a sign-out forgets it.
    public init(
        storage: any TokenStorage,
        coordinator: TokenRefreshCoordinator = TokenRefreshCoordinator(),
        urlSession: URLSession = .studAppHardened,
        browserSession: (any BrowserAuthSession)? = nil,
        appVersion: String? = nil,
        attestor: any DeviceAttesting = NoDeviceAttestor(),
        deviceIds: (any DeviceIdStore)? = nil,
        configurationProvider: @Sendable @escaping (String) async throws -> OAuth2Configuration
    ) {
        self.storage = storage
        self.coordinator = coordinator
        self.urlSession = urlSession
        self.browserSession = browserSession
        self.appVersion = appVersion
        self.attestor = attestor
        self.deviceIds = deviceIds
        self.configurationProvider = configurationProvider
    }

    // MARK: - AuthService

    /// Runs the interactive browser login for the organization and stores the resulting tokens.
    public func authorize(organization: Organization) async throws -> OAuth2Tokens {
        try await self.authorize(organization: organization, device: nil)
    }

    /// The browser login of a site with app-connect: the code exchange names
    /// the device and carries the app's attestation when the site asks for
    /// one.
    public func authorize(organization: Organization, device: DeviceIdentity) async throws -> OAuth2Tokens {
        try await self.authorize(organization: organization, device: Optional(device))
    }

    private func authorize(organization: Organization, device: DeviceIdentity?) async throws -> OAuth2Tokens {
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
        let sent = SentAttestation()
        let tokens = try await browserSession.authorize(
            configuration: config,
            scopes: organization.oauth2Scopes,
            tokenParameters: self.tokenParameters(device: device, organization: organization, sent: sent),
            discard: { tokens in
                Task { await self.revokeInBackground(tokens.refreshToken, config: config) }
            }
        )
        try await self.keepSignIn(tokens, proof: sent.value, for: organization)
        return tokens
    }

    /// The fields a code exchange carries for `device`; none without one.
    private func tokenParameters(
        device: DeviceIdentity?,
        organization: Organization,
        sent: SentAttestation
    ) -> TokenParameters {
        guard let device else { return { [:] } }
        let attestor = self.attestor
        return {
            let fields = await attestor.attestationFields(orgId: organization.id, attestation: organization.attestation)
            sent.set(fields)
            var parameters = [
                "device_id": device.deviceId,
                "device_name": device.name,
                "platform": DeviceIdentity.platform
            ]
            for (name, value) in fields.pairs {
                parameters[name] = value
            }
            return parameters
        }
    }

    /// Redeems a pairing code at the organisation's token endpoint and
    /// stores the tokens. The code is sent once and not kept.
    public func redeemPairingCode(
        _ code: PairingCode,
        for organization: Organization,
        device: DeviceIdentity
    ) async throws -> PairingResult {
        let attestation = await self.attestor.attestationFields(
            orgId: organization.id,
            attestation: organization.attestation
        )
        var request = PairingGrant.request(
            code: code,
            organization: organization,
            device: device,
            attestation: attestation
        )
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
        try await self.keepSignIn(tokens, proof: attestation, for: organization)
        return PairingResult(tokens: tokens, confirmedNoticeVersion: PairingGrant.confirmedNoticeVersion(in: data))
    }

    /// Stores the tokens of a new sign-in and revokes those it does not keep:
    /// its own when the user cancelled while the request was still running or
    /// they cannot be stored, otherwise the ones they replace.
    private func keepSignIn(
        _ tokens: OAuth2Tokens,
        proof: AttestationFields,
        for organization: Organization
    ) async throws {
        let config = try? OAuth2Configuration(organization: organization)
        do {
            guard Task.isCancelled == false else { throw AuthError.userCancelled }
            UnfinishedSignIn.begin(organization)
            let replaced = try await self.storeSignIn(tokens, proof: proof, for: organization.id)
            if replaced != tokens.refreshToken { self.revokeInBackground(replaced, config: config) }
        } catch {
            self.revokeInBackground(tokens.refreshToken, config: config)
            throw error
        }
    }

    /// Persists the tokens of a new sign-in – the refresh path uses them
    /// from here on. A refresh of the previous session still in flight is
    /// outdated now. The key of `proof` is stored in the same write: with two
    /// sign-ins at once, the tokens of one never end up with the key of the
    /// other. Returns the refresh token that was stored before.
    private func storeSignIn(
        _ tokens: OAuth2Tokens,
        proof: AttestationFields,
        for orgId: String
    ) async throws -> String? {
        self.generations[orgId, default: 0] += 1
        let storage = self.storage
        let attestor = self.attestor
        let replaced = try await self.serializedWrite {
            let previous = try? await storage.loadTokens(for: orgId)?.refreshToken
            try await storage.saveTokens(tokens, for: orgId)
            attestor.signedIn(with: proof, orgId: orgId)
            return previous
        }
        FreshSignIn.clear()
        return replaced
    }

    /// Refreshes the tokens for `orgId` via the refresh token and persists the result.
    public func refresh(for orgId: String) async throws -> OAuth2Tokens {
        let config = try await configurationProvider(orgId)
        let storage = self.storage // capture for Sendable closure
        let urlSession = self.urlSession
        let generation = self.generations[orgId, default: 0]
        let epoch = SessionEpoch.shared.current
        let appVersion = self.appVersion
        let attestor = self.attestor

        do {
            return try await self.coordinator.refresh(orgId: orgId) {
                // Fetch current tokens
                guard let current = try await storage.loadTokens(for: orgId) else {
                    throw AuthError.notAuthenticated
                }
                guard let refreshToken = current.refreshToken else {
                    throw AuthError.invalidGrant
                }

                // The site's proof of the device: an assertion with its key,
                // or a key added under `observe`.
                let proof = try await attestor.refreshFields(
                    orgId: orgId,
                    clientId: config.clientId,
                    refreshToken: refreshToken,
                    attestation: config.attestation
                )

                // POST to the token endpoint
                let newTokens = try await Self.performRefresh(
                    refreshToken: refreshToken,
                    config: config,
                    appVersion: appVersion,
                    proof: proof,
                    using: urlSession,
                    preservingSubFrom: current
                )

                // Persist – unless the session ended while the request ran.
                try await self.persistRefreshed(newTokens, proof: proof, config: config, generation: generation)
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
    /// that logout's delete behind this write. The key id of `proof` is kept
    /// in the same write, so a sign-out never finds it stored afterwards.
    /// Tokens that come too late are revoked: the sign-out only knew the ones
    /// they replaced.
    private func persistRefreshed(
        _ tokens: OAuth2Tokens,
        proof: AttestationFields,
        config: OAuth2Configuration,
        generation: Int
    ) async throws {
        let orgId = config.organizationId
        let storage = self.storage
        let attestor = self.attestor
        try await self.serializedWrite {
            // Checked when the write is due, not when it was queued: a logout
            // or sign-in queued before has already run by then.
            guard await self.generation(of: orgId) == generation else {
                Self.logger.info("Token refresh finished after the session ended – result discarded.")
                await self.revokeInBackground(tokens.refreshToken, config: config)
                throw AuthError.notAuthenticated
            }
            try await storage.saveTokens(tokens, for: orgId)
            attestor.accepted(proof, orgId: orgId)
        }
    }

    private func generation(of orgId: String) -> Int {
        self.generations[orgId, default: 0]
    }

    /// Runs `write` after every write issued before it has finished.
    private func serializedWrite<Value: Sendable>(
        _ write: @Sendable @escaping () async throws -> Value
    ) async throws -> Value {
        let previous = self.lastWrite
        let task = Task {
            await previous.value
            return try await write()
        }
        self.lastWrite = Task { _ = try? await task.value }
        return try await task.value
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

    /// Clears the stored tokens, the App Attest key and the device id, and, where the organisation supports it,
    /// revokes the refresh token server-side afterwards.
    ///
    /// The clear comes first and depends on nothing else. The revoke needs
    /// the organisation's configuration, a local read from the stored
    /// session; it is resolved before this returns, because the caller
    /// deletes that session next. Only the request itself is not waited for:
    /// sign-out must not sit on the network. Stud.IP's core has no revocation
    /// endpoint; the app-connect plugin announces one in the discovery, and
    /// the revoke runs only where a site's discovery carries it.
    public func logout(for orgId: String) async throws {
        let configurationProvider = self.configurationProvider
        try await self.logout(orgId: orgId) { try await configurationProvider(orgId) }
    }

    /// The same for a sign-in without a stored session: the endpoints come
    /// from `organization` itself.
    public func logout(organization: Organization) async throws {
        try await self.logout(orgId: organization.id) { try OAuth2Configuration(organization: organization) }
    }

    private func logout(
        orgId: String,
        configuration: @Sendable () async throws -> OAuth2Configuration
    ) async throws {
        // First, before any suspension point: a refresh in flight must find
        // its session ended when it comes back.
        self.generations[orgId, default: 0] += 1
        FreshSignIn.require()
        let storage = self.storage
        let attestor = self.attestor
        let deviceIds = self.deviceIds
        let (refreshToken, deletion) = try await self.serializedWrite {
            let stored = try? await storage.loadTokens(for: orgId)?.refreshToken
            attestor.forget(orgId: orgId)
            try? deviceIds?.deleteDeviceId(for: orgId)
            let deletion: Result<Void, any Error>
            do {
                deletion = try await .success(storage.deleteTokens(for: orgId))
            } catch {
                deletion = .failure(error)
            }
            return (stored, deletion)
        }
        // A token the Keychain keeps must at least be worth nothing.
        if let refreshToken { await self.revokeInBackground(refreshToken, config: try? configuration()) }
        try deletion.get()
        UnfinishedSignIn.finish(orgId: orgId)
    }

    // MARK: - Private

    /// Revokes `refreshToken` where the site announces an endpoint, without
    /// making the caller wait for the network.
    private func revokeInBackground(_ refreshToken: String?, config: OAuth2Configuration?) {
        guard let refreshToken, let config, let revocationUrl = config.revocationUrl else { return }
        let urlSession = self.urlSession
        let appVersion = self.appVersion
        // Utility, not background: the system may hold background work back
        // until the app is suspended, and the token would stay valid.
        Task.detached(priority: .utility) {
            await Self.bestEffortRevoke(
                refreshToken: refreshToken,
                clientId: config.clientId,
                revocationUrl: revocationUrl,
                appVersion: appVersion,
                using: urlSession
            )
        }
    }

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
        request.httpBody = Data(FormEncoding.encode([
            ("token", refreshToken),
            ("token_type_hint", "refresh_token"),
            ("client_id", clientId)
        ]).utf8)
        _ = try? await urlSession.data(for: request)
    }

    /// HTTP POST to the token endpoint with `grant_type=refresh_token`.
    /// Static so the closure body in `refresh(for:)` does not need a `self`
    /// capture (Strict Concurrency `targeted`).
    private static func performRefresh(
        refreshToken: String,
        config: OAuth2Configuration,
        appVersion: String?,
        proof: AttestationFields,
        using urlSession: URLSession,
        preservingSubFrom previous: OAuth2Tokens
    ) async throws -> OAuth2Tokens {
        var request = URLRequest(url: config.tokenUrl)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.announceAppVersion(appVersion)

        request.httpBody = Data(FormEncoding.encode([
            ("grant_type", "refresh_token"),
            ("refresh_token", refreshToken),
            ("client_id", config.clientId)
        ] + proof.pairs).utf8)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw AuthError.networkUnavailable
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthError.malformedResponse(reason: "Response is not an HTTPURLResponse")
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
}
