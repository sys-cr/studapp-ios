//
//  OAuth2Tokens.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  OAuth 2.0 token bundle.
//
//  Constraints:
//     Token storage in the Keychain (this struct's schema is the
//                Codable roundtrip; `sub` is used as the Keychain
//                account).
//

import Foundation

/// A set of OAuth 2.0 tokens for a university. Stored per organization
/// in the Keychain (see TokenStorage / KeychainTokenStorage).
public struct OAuth2Tokens: Sendable, Equatable, Codable {
    /// Bearer access token sent in the `Authorization: Bearer …` header to
    /// the JSON:API.
    public let accessToken: String

    /// Optional refresh token. Stud.IP OAuth 2.0 servers usually issue one,
    /// but that is not guaranteed – the refresh coordinator must handle
    /// `nil` gracefully (user has to log in again).
    public let refreshToken: String?

    /// Expiry timestamp of the access token. Computed by the auth service
    /// from `expires_in` (seconds) + local receive time.
    public let expiresAt: Date

    /// Scopes granted by the server (may be a subset of those requested).
    public let scope: [String]

    /// Token type. For Stud.IP always `Bearer`; the OAuth 2.0 spec allows
    /// others in theory. Default: `Bearer`.
    public let tokenType: String

    /// Sub claim from the ID token (user identifier on the Stud.IP side).
    /// Used as `kSecAttrAccount` in the Keychain.
    /// `nil` is allowed for Stud.IP servers that do not issue an OIDC
    /// ID token with `sub` – storage then uses a default account.
    public let sub: String?

    /// Creates a token set from its individual values.
    public init(
        accessToken: String,
        refreshToken: String?,
        expiresAt: Date,
        scope: [String],
        tokenType: String = "Bearer",
        sub: String? = nil
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.scope = scope
        self.tokenType = tokenType
        self.sub = sub
    }

    /// `true` if the access token is currently expired.
    public var isExpired: Bool {
        self.expiresAt <= Date()
    }

    /// `true` if the access token will expire within `seconds` seconds.
    /// Used by the refresh coordinator for eager refresh – a token that
    /// expires in 30 s is refreshed BEFORE the next API call so the call
    /// does not fail with 401.
    ///
    /// - Parameter seconds: Lead-in window in seconds (e.g. 60).
    /// - Returns: `true` if `expiresAt` is reached or already passed
    ///            within the next `seconds` seconds.
    public func willExpireSoon(within seconds: TimeInterval) -> Bool {
        self.expiresAt.timeIntervalSinceNow <= seconds
    }
}
