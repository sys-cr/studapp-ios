//
//  AuthError.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Error types for the auth layer.
//

import Foundation
import StudIpCore

/// Errors from the OAuth 2.0 auth layer.
///
/// The UI must handle all cases gracefully:
/// - `.userCancelled` → do not show an error sheet, just return to org selection
/// - `.invalidGrant` → restart login flow (refresh token invalid)
/// - `.networkUnavailable` → "no connection" banner, retry button
/// - others → error sheet with details + retry
public enum AuthError: Error, Sendable, Equatable {
    /// User cancelled the browser auth flow.
    /// UI handling: return to org selection, **no** error banner.
    case userCancelled

    /// Refresh token was rejected by the server (`invalid_grant`).
    /// UI handling: delete tokens, user must log in again.
    case invalidGrant

    /// The plugin's token endpoint refused the person: blocked for the app,
    /// or an account the institution keeps out.
    /// UI handling: end the session and say why; signing in again cannot help.
    case accessRefused(AccessRefusal)

    /// Generic 401 or 403 from the token endpoint.
    case authorizationFailed(status: Int, body: String?)

    /// Network not reachable.
    case networkUnavailable

    /// Token-endpoint response has an unexpected JSON schema.
    case malformedResponse(reason: String)

    /// The authorization response named another issuer than the server the
    /// request went to (RFC 9207 `iss`). The code is not redeemed.
    /// UI handling: like any other failed sign-in.
    case issuerMismatch

    /// The organisation record cannot be turned into an OAuth configuration:
    /// an endpoint with an insecure scheme, or a redirect URI that does not
    /// parse. The site data is at fault, so the sign-in ends with a message
    /// instead of a crash.
    case invalidConfiguration(reason: String)

    /// Before login: no tokens found for the requested org.
    /// UI handling: start login flow.
    case notAuthenticated

    /// The call cannot run in this setup, for example `authorize` without
    /// a presenter.
    case notImplementedYet(reason: String)
}

public extension AuthError {
    /// Redacts token-like values from a raw token-endpoint response body
    /// before it is carried in `authorizationFailed`, so a value that may
    /// later reach a log or telemetry sink cannot leak credentials.
    /// Caps the length to keep diagnostic value without retaining large
    /// payloads. A well-behaved RFC 6749 error
    /// response carries no tokens; this guards the misbehaving server.
    static func scrubbedBody(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return raw }
        let sensitiveKeys = ["access_token", "refresh_token", "id_token", "code", "client_secret", "assertion"]
        var scrubbed = raw
        for key in sensitiveKeys {
            // Match `"key":"<value>"` or `key=<value>` and redact the value.
            let jsonPattern = "(\"\(key)\"\\s*:\\s*\")[^\"]*(\")"
            let formPattern = "(\(key)=)[^&\\s]*"
            for pattern in [jsonPattern, formPattern] {
                if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                    let range = NSRange(scrubbed.startIndex..., in: scrubbed)
                    let template = pattern == jsonPattern ? "$1<redacted>$2" : "$1<redacted>"
                    scrubbed = regex.stringByReplacingMatches(in: scrubbed, range: range, withTemplate: template)
                }
            }
        }
        return String(scrubbed.prefix(512))
    }
}
