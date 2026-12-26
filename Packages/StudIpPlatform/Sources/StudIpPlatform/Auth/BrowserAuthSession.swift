//
//  BrowserAuthSession.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Browser-based OAuth 2.0 Authorization Code flow.
//
//  Purpose: place the UIKit / AppAuth-iOS part of the login flow behind an
//  abstract protocol so that
//
//    1. OAuth2AuthService stays pure domain logic (no `import UIKit`,
//       no `import AppAuth`).
//    2. Tests can inject a deterministic MockBrowserAuthSession without
//       opening a real browser sheet.
//    3. The SwiftUI view is not polluted with AppAuth internals.
//
//  Constraints:
//      PKCE-S256 is enforced in the production implementation.
//      No PII in logs – implementations scrub tokens and auth codes
//                       before every log entry.
//

import Foundation
import StudIpCore

/// Browser-based Authorization Code flow.
///
/// An implementation handles:
/// - Launching the browser auth session (e.g. `ASWebAuthenticationSession`
///   or `SFSafariViewController` via AppAuth-iOS).
/// - Generating a PKCE code verifier + code challenge (S256).
/// - Receiving the redirect URI with the authorization code.
/// - Exchanging the code for tokens at the token endpoint.
/// - Returning the fresh OAuth2Tokens.
///
/// The implementation is injected into OAuth2AuthService.
/// `Sendable` because it is passed across `actor` boundaries.
public protocol BrowserAuthSession: Sendable {
    /// Performs the full Authorization Code flow.
    ///
    /// - Parameters:
    ///   - configuration: Endpoints + client ID + redirect URI for a
    ///     specific university.
    ///   - scopes: OAuth 2.0 scopes (default set see Organization.oauth2Scopes).
    /// - Returns: Fresh tokens after a successful browser flow + code exchange.
    /// - Throws: AuthError. In particular `.userCancelled` when the user
    ///   cancels the browser sheet.
    func authorize(
        configuration: OAuth2Configuration,
        scopes: [String]
    ) async throws -> OAuth2Tokens

    /// The flow above with more fields in the code exchange, asked for once
    /// the browser returned the code: the device of the sign-in and the
    /// app's attestation, whose challenge must not age while the person
    /// signs in. `discard` gets tokens that arrive after the flow already
    /// ended, because the person cancelled during the code exchange.
    func authorize(
        configuration: OAuth2Configuration,
        scopes: [String],
        tokenParameters: @escaping TokenParameters,
        discard: @escaping DiscardTokens
    ) async throws -> OAuth2Tokens
}

/// The extra fields of a code exchange, produced right before it.
public typealias TokenParameters = @Sendable () async -> [String: String]

/// Takes tokens nobody waits for any more.
public typealias DiscardTokens = @Sendable (OAuth2Tokens) -> Void

public extension BrowserAuthSession {
    /// Sessions without extra fields (test doubles) run the plain flow.
    func authorize(
        configuration: OAuth2Configuration,
        scopes: [String],
        tokenParameters _: @escaping TokenParameters,
        discard _: @escaping DiscardTokens
    ) async throws -> OAuth2Tokens {
        try await self.authorize(configuration: configuration, scopes: scopes)
    }
}
