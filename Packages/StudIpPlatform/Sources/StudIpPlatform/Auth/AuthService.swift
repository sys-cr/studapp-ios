//
//  AuthService.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  High-level auth-service protocol.
//
//  Production implementation: OAuth2AuthService.
//

import Foundation
import StudIpCore

/// Callback for a session that a token refresh proved dead. Carries the
/// affected `orgId`. Declared as a named alias so the app target and the
/// package agree on one closure type irrespective of their language-mode
/// isolation inference.
public typealias SessionExpirationHandler = @Sendable (String) async -> Void

/// Callback for a session the plugin refused outright (the person is blocked
/// for the app, or admin and root are kept out). Carries the affected `orgId`,
/// the reason and the session the refused request started in. Named alias
/// for the same cross-isolation reason as ``SessionExpirationHandler``.
public typealias AccessRefusedHandler = @Sendable (String, AccessRefusal, SessionEpoch.Token) async -> Void

/// High-level interface for the app layer. Feature code talks
/// exclusively to this protocol, never directly to `AppAuth-iOS` or
/// `URLSession`.
///
/// `Actor`-isolated – for refresh serialization.
public protocol AuthService: Actor {
    /// Starts the OAuth 2.0 Authorization Code flow for an organization.
    /// The result is a fresh token set that is persisted in storage.
    ///
    /// - Parameter organization: University to log in to.
    /// - Returns: Tokens after a successful browser auth + code exchange.
    /// - Throws: AuthError (in particular `.userCancelled` if the user
    ///           cancels the browser flow).
    func authorize(organization: Organization) async throws -> OAuth2Tokens

    /// The browser sign-in of a site with app-connect: the code exchange
    /// names `device`, so the site connects it at once, and carries the
    /// app's attestation when the site asks for one.
    func authorize(organization: Organization, device: DeviceIdentity) async throws -> OAuth2Tokens

    /// Redeems a pairing code from the person's Stud.IP profile at the
    /// organisation's token endpoint and stores the resulting tokens – the
    /// one sign-in without the system browser. Only after the person
    /// confirmed the host.
    ///
    /// - Returns: The tokens, and which operator's notice the person
    ///   confirmed with the code.
    /// - Throws: ``PairingError`` for a refused code, `AuthError` otherwise.
    func redeemPairingCode(
        _ code: PairingCode,
        for organization: Organization,
        device: DeviceIdentity
    ) async throws -> PairingResult

    /// Refreshes tokens for an organization. Uses TokenRefreshCoordinator
    /// so that concurrent refresh requests are coalesced into a single
    /// network call.
    ///
    /// - Throws: `.invalidGrant` if the refresh token was rejected by the
    ///           server – UI must return to the login flow.
    func refresh(for orgId: String) async throws -> OAuth2Tokens

    /// Returns the current tokens, if any – without refreshing.
    func currentTokens(for orgId: String) async throws -> OAuth2Tokens?

    /// Registers a handler that fires when a token refresh proves the
    /// session dead (refresh token rejected by the server). When the
    /// handler is invoked the tokens are already deleted from storage –
    /// the app layer must tear the session down (clear local org data,
    /// route back to login) instead of keeping a stale cache session
    /// alive behind silent 401s.
    ///
    /// The request that ran into the dead grant waits for the handler, so
    /// the handler must not wait for that request in turn.
    ///
    /// Passing `nil` removes a previously registered handler.
    func setSessionExpirationHandler(_ handler: SessionExpirationHandler?)

    /// Registers a handler that fires when the plugin refused the person's app
    /// access outright: a `403` block or privileged answer, or a token
    /// refresh refused for that reason (the tokens are still stored then).
    /// The app layer ends the session and shows the matching notice. The
    /// refused request waits for the handler, so the handler must not wait
    /// for that request in turn. Passing `nil` removes it.
    func setAccessRefusedHandler(_ handler: AccessRefusedHandler?)

    /// Invokes the registered access-refused handler, if any. Called by the
    /// JSON:API clients through the factory when they see the refusal;
    /// `epoch` is the session their request started in.
    func reportAccessRefused(orgId: String, reason: AccessRefusal, epoch: SessionEpoch.Token) async

    /// Logout flow:
    /// 1. Delete tokens from storage
    /// 2. (Best-effort) token revoke at the server (RFC 7009), with the
    ///    endpoint of the stored session – so call this before deleting it
    ///
    /// Org-scoped data in Core Data is cleared
    /// by the respective subsystems (see
    /// `PersistenceController.clearOrgData`).
    func logout(for orgId: String) async throws

    /// ``logout(for:)`` for a sign-in that never became a session: the
    /// revocation endpoint comes from `organization`.
    func logout(organization: Organization) async throws
}

public extension AuthService {
    /// Services without device binding (previews, test doubles) sign in
    /// as before.
    func authorize(organization: Organization, device _: DeviceIdentity) async throws -> OAuth2Tokens {
        try await self.authorize(organization: organization)
    }

    /// Services that revoke nothing (previews, test doubles) only delete.
    func logout(organization: Organization) async throws {
        try await self.logout(for: organization.id)
    }

    /// Services that do not track access refusals (previews, test doubles)
    /// ignore the handler and the report.
    func setAccessRefusedHandler(_: AccessRefusedHandler?) {}
    func reportAccessRefused(orgId _: String, reason _: AccessRefusal, epoch _: SessionEpoch.Token) async {}

    /// Services without pairing (previews, test doubles) refuse it.
    func redeemPairingCode(
        _: PairingCode,
        for _: Organization,
        device _: DeviceIdentity
    ) async throws -> PairingResult {
        throw PairingError.pairingDisabled
    }

    /// An access token for a request: the stored one, refreshed first when
    /// it expires within 30 seconds. Every client that sends a bearer goes
    /// through here, so none of them starts with a token that dies in flight.
    func validAccessToken(for orgId: String) async throws -> String {
        guard let tokens = try await self.currentTokens(for: orgId) else {
            throw AuthError.notAuthenticated
        }
        if tokens.willExpireSoon(within: 30) {
            return try await self.refresh(for: orgId).accessToken
        }
        return tokens.accessToken
    }
}
