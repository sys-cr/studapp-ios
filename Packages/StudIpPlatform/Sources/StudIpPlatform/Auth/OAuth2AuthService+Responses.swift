//
//  OAuth2AuthService+Responses.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Reading the token endpoint's answers: a token response, a dead grant,
//  and the attestation a code exchange carried.
//

import Foundation
import StudIpCore

extension OAuth2AuthService {
    /// Markers of league/oauth2-server's grant and client errors. Stud.IP
    /// (6.2 and later) does not catch `OAuthServerException` at the token
    /// endpoint, so the error arrives as its generic HTML 500 page – which
    /// still carries the exception message, in production as in development.
    static let deadGrantMarkers = [
        "refresh token is invalid", // invalidRefreshToken, invalidGrant
        "Client authentication failed", // invalidClient
        // The stack trace of a development page. The class alone says
        // nothing: it also stands for a server error or a malformed request.
        "OAuthServerException::invalidRefreshToken",
        "OAuthServerException::invalidGrant",
        "OAuthServerException::invalidClient"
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

    static func parseTokenResponse(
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
            throw AuthError.malformedResponse(reason: "JSON parsing failed: \(error)")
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

/// The attestation a code exchange carried, handed from the exchange back
/// to the sign-in once the tokens arrived.
final class SentAttestation: @unchecked Sendable {
    private let lock = NSLock()
    private var fields = AttestationFields.none

    var value: AttestationFields {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.fields
    }

    func set(_ fields: AttestationFields) {
        self.lock.lock()
        self.fields = fields
        self.lock.unlock()
    }
}
