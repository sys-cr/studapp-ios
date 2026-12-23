//
//  OAuth2Configuration.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  OAuth 2.0 configuration of a university.
//
//  Bridge layer: domain (`Organization`) → auth layer (`OAuth2Configuration`).
//  Auth code should not touch `Organization` directly – it receives all
//  auth-relevant values via this struct.
//

import Foundation
import StudIpCore

/// Full OAuth 2.0 public-client configuration for **one** university.
///
/// Constructed either directly from the OAuth2 fields or via the
/// convenience init from a StudIpCore/Organization.
///
/// Constraints:
/// -  PKCE-S256 is not configurable here – the auth service always
///    enforces it.
/// -  Tenant isolation: organizationId is mandatory; the auth service
///    uses it as the Keychain service name.
public struct OAuth2Configuration: Sendable, Equatable {
    /// Slug of the university (`Organization.id`). Used by KeychainTokenStorage
    /// as the service name.
    public let organizationId: String

    /// OAuth 2.0 authorize endpoint.
    public let authorizeUrl: URL

    /// OAuth 2.0 token endpoint (for the code exchange + refresh).
    public let tokenUrl: URL

    /// Optional RFC 7009 revocation endpoint. When `nil`, logout only
    /// clears tokens locally. When set, logout additionally performs a
    /// best-effort POST to invalidate the refresh token server-side. Comes
    /// from the site's discovery (`oauth2.revocationEndpoint`); Stud.IP's
    /// core publishes none, so it is set only where the site announces one.
    public let revocationUrl: URL?

    /// Public client ID (no secret).
    public let clientId: String

    /// Custom-URL-scheme redirect of the app:
    /// `de.studapp2.open:/oauth2/callback` (identical for every organization).
    public let redirectUri: URL

    /// Requested scopes (typically `["openid", "profile", "email"]`).
    public let scopes: [String]

    /// The app check of the site (discovery `attestation`); `nil` when it
    /// asks for none.
    public let attestation: OrganizationAttestation?

    /// Creates a configuration from explicit OAuth 2.0 endpoint and client values.
    ///
    /// - Throws: ``AuthError/invalidConfiguration(reason:)`` when an endpoint
    ///   that carries the PKCE challenge or the tokens uses an insecure scheme.
    public init(
        organizationId: String,
        authorizeUrl: URL,
        tokenUrl: URL,
        revocationUrl: URL? = nil,
        clientId: String,
        redirectUri: URL,
        scopes: [String],
        attestation: OrganizationAttestation? = nil
    ) throws {
        // Defense-in-depth (alongside the discovery's origin rule): every
        // OAuth endpoint that carries the PKCE challenge or tokens must be
        // HTTPS. Loopback hosts are exempt so a local Stud.IP
        // (`http://localhost:8062`) keeps working in development.
        try Self.requireSecureScheme(authorizeUrl, label: "authorizeUrl", org: organizationId)
        try Self.requireSecureScheme(tokenUrl, label: "tokenUrl", org: organizationId)
        if let revocationUrl {
            try Self.requireSecureScheme(revocationUrl, label: "revocationUrl", org: organizationId)
        }

        self.organizationId = organizationId
        self.authorizeUrl = authorizeUrl
        self.tokenUrl = tokenUrl
        self.revocationUrl = revocationUrl
        self.clientId = clientId
        self.redirectUri = redirectUri
        self.scopes = scopes
        self.attestation = attestation
    }

    /// Refuses an OAuth endpoint with an insecure scheme
    /// (``OrganizationURLPolicy``): `https`, or `http` on a local host in
    /// debug builds.
    private static func requireSecureScheme(_ url: URL, label: String, org: String) throws {
        guard !OrganizationURLPolicy.isAllowedURL(url) else { return }
        throw AuthError.invalidConfiguration(
            reason: "\(org): \(label) uses an insecure URL"
        )
    }

    /// Convenience init from an Organization.
    ///
    /// The redirect URI is parsed from the organization's string field.
    ///
    /// Every value here comes from the site's discovery answer, so a record
    /// that breaks the rules is bad input, not a programming error: it ends
    /// the sign-in with a message rather than the process.
    ///
    /// - Throws: ``AuthError/invalidConfiguration(reason:)`` when the redirect
    ///   URI names no scheme or an endpoint uses an insecure scheme.
    public init(organization: Organization) throws {
        // A string without a scheme parses as a relative URL, which AppAuth
        // cannot match a callback against – so the scheme is the check.
        guard let redirectURL = URL(string: organization.oauth2RedirectUri),
              redirectURL.scheme?.isNotEmpty == true
        else {
            throw AuthError.invalidConfiguration(
                reason: "\(organization.id): oauth2RedirectUri names no scheme"
            )
        }

        try self.init(
            organizationId: organization.id,
            authorizeUrl: organization.oauth2AuthorizeUrl,
            tokenUrl: organization.oauth2TokenUrl,
            revocationUrl: organization.oauth2RevocationUrl,
            clientId: organization.oauth2ClientId,
            redirectUri: redirectURL,
            scopes: organization.oauth2Scopes,
            attestation: organization.attestation
        )
    }
}
