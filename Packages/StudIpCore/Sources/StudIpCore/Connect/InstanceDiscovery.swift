//
//  InstanceDiscovery.swift
//  StudIpCore / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Reads the answer of `GET /jsonapi.php/v1/app-connect/discovery` and
//  turns it into the app's `Organization`. Nothing about an instance is
//  compiled into the app; everything comes from here.
//
//  Rules:
//    - `payloadVersion` above the known one → the app needs an update.
//    - `instance` and `oauth2` with their required fields must be present.
//    - JSON:API, authorize, token and revocation endpoints and the base URL
//      share scheme, host and port with the discovery request – the token
//      endpoint of the plugin included. Every instance shares one redirect
//      URI, so a code and its PKCE verifier may only ever go back to the
//      server that issued them.
//    - The base URL may name a path (a site installed below `/studip/`);
//      the JSON:API URL lies inside it, and every web page the app builds
//      or accepts for the site stays below it (``SiteURLs``).
//    - Every endpoint and the base URL stay below the base path of the
//      address the discovery was asked at (`example.org/studip`).
//    - A redirect URI other than the app's makes the answer invalid; PKCE
//      must be `S256`.
//    - Optional blocks with bad values are dropped, never fatal; unknown
//      fields and blocks are ignored.
//

import Foundation

/// A validated discovery answer.
public struct InstanceDiscovery: Equatable, Sendable {
    /// The organisation built from the answer; `id` is the address
    /// (``InstanceAddress/id``).
    public let organization: Organization
    /// Whether the instance accepts pairing codes (`pairing` block).
    public let supportsPairing: Bool

    /// Creates a discovery result.
    public init(organization: Organization, supportsPairing: Bool) {
        self.organization = organization
        self.supportsPairing = supportsPairing
    }
}

/// Why an instance cannot be connected.
public enum DiscoveryError: Error, Equatable, Sendable {
    /// The host does not answer the discovery route (plugin missing or
    /// the app connection switched off).
    case notAvailable
    /// The instance speaks a newer payload version than this app.
    case updateRequired
    /// The answer breaks the data contract.
    case invalid(DiscoveryViolation)
    /// Network failure, timeout or an unexpected status.
    case unreachable
}

/// The contract rule an invalid answer breaks. Logged, never shown.
public enum DiscoveryViolation: String, Error, Sendable, Equatable {
    case malformed, missingField, insecureURL, foreignOrigin, outsideSite, redirectUri, pkce, scopes, tooLarge
}

/// Validates a discovery answer for the address it was fetched from.
public enum DiscoveryValidator {
    /// Highest payload version this app understands.
    public static let supportedPayloadVersion = 1
    /// The redirect URI every instance must name, if it names one.
    public static let redirectUri = "de.studapp2.open:/oauth2/callback"

    /// Checks `data` and builds the organisation for `address`.
    public static func validate(
        _ data: Data,
        for address: InstanceAddress
    ) -> Result<InstanceDiscovery, DiscoveryError> {
        let decoder = JSONDecoder()
        guard let version = try? decoder.decode(VersionProbe.self, from: data).payloadVersion else {
            return .failure(.invalid(.malformed))
        }
        guard version <= self.supportedPayloadVersion else { return .failure(.updateRequired) }
        guard version == self.supportedPayloadVersion else { return .failure(.invalid(.malformed)) }
        let payload: DiscoveryPayload
        do {
            payload = try decoder.decode(DiscoveryPayload.self, from: data)
        } catch {
            return .failure(.invalid(.missingField))
        }
        return Result {
            try self.checkEndpoints(payload, for: address)
            try self.checkOAuth(payload.oauth2)
            return try InstanceDiscovery(
                organization: self.organization(from: payload, address: address),
                supportsPairing: payload.pairing?.version == 1
            )
        }
        .mapError { .invalid($0 as? DiscoveryViolation ?? .malformed) }
    }

    // MARK: - Checks

    private static func checkEndpoints(_ payload: DiscoveryPayload, for address: InstanceAddress) throws {
        let instance = payload.instance
        let oauth = payload.oauth2
        let endpoints = [instance.baseUrl, instance.jsonApiUrl, oauth.authorizationEndpoint, oauth.tokenEndpoint]
            + [oauth.revocationEndpoint].compactMap { $0 }
        for endpoint in endpoints {
            guard OrganizationURLPolicy.isAllowedURL(endpoint) else { throw DiscoveryViolation.insecureURL }
            guard CrossOriginRedirectGuard.isSameOrigin(endpoint, address.baseURL) else {
                throw DiscoveryViolation.foreignOrigin
            }
        }
        // Nothing the discovery names leaves the base path it was asked at.
        guard let addressRoot = SiteURLs.directory(address.baseURL),
              endpoints.allSatisfy({ SiteURLs.isPage($0, of: addressRoot) })
        else { throw DiscoveryViolation.outsideSite }
        // A site installed below a path keeps its JSON:API inside that path.
        guard let root = SiteURLs.directory(instance.baseUrl),
              SiteURLs.isPage(instance.jsonApiUrl, of: root)
        else { throw DiscoveryViolation.outsideSite }
    }

    private static func checkOAuth(_ oauth: DiscoveryPayload.OAuth2) throws {
        guard oauth.redirectUri == nil || oauth.redirectUri == self.redirectUri else {
            throw DiscoveryViolation.redirectUri
        }
        guard oauth.pkce == "S256" else { throw DiscoveryViolation.pkce }
        guard oauth.scopes.isEmpty == false, oauth.scopes.allSatisfy({ $0.isEmpty == false }) else {
            throw DiscoveryViolation.scopes
        }
        guard oauth.clientId.isEmpty == false else { throw DiscoveryViolation.missingField }
    }

    // MARK: - Organization

    private static func organization(from payload: DiscoveryPayload, address: InstanceAddress) throws -> Organization {
        let instance = payload.instance
        let name = instance.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.isEmpty == false else { throw DiscoveryViolation.missingField }
        guard let root = SiteURLs.directory(instance.baseUrl) else { throw DiscoveryViolation.outsideSite }
        return Organization(
            id: address.id,
            title: name,
            shortTitle: instance.shortName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            jsonApiBaseUrl: self.withTrailingSlash(instance.jsonApiUrl),
            oauth2AuthorizeUrl: payload.oauth2.authorizationEndpoint,
            oauth2TokenUrl: payload.oauth2.tokenEndpoint,
            oauth2ClientId: payload.oauth2.clientId,
            oauth2RedirectUri: self.redirectUri,
            oauth2Scopes: payload.oauth2.scopes,
            studipVersion: instance.studipVersion,
            features: payload.features?.enabled ?? [],
            switchedOffFeatures: payload.features?.switchedOff ?? [],
            accentColorHex: payload.branding?.accentColorHex,
            supportEmail: SupportEmailSanitizer.sanitized(instance.supportEmail),
            webHomeUrl: root,
            studIpWebUrl: root,
            externalLinks: payload.links?.externalLinks ?? [],
            mensaProvider: payload.links?.mensaProvider,
            pollIntervals: payload.pollIntervals?.intervals,
            oauth2RevocationUrl: payload.oauth2.revocationEndpoint,
            logoUrl: payload.branding?.safeLogoUrl,
            backgroundSyncIntervalMinutes: payload.sync?.backgroundIntervalMinutes,
            disclaimer: Self.disclaimer(from: instance.disclaimer),
            attestation: Self.attestation(from: payload.attestation, address: address)
        )
    }

    /// The app check, when its challenge endpoint is a page of the site the
    /// discovery came from; otherwise ignored, so the app never sends a
    /// challenge request elsewhere.
    private static func attestation(
        from wire: DiscoveryPayload.Attestation?,
        address: InstanceAddress
    ) -> OrganizationAttestation? {
        guard let wire, wire.version == 1,
              OrganizationURLPolicy.isAllowedURL(wire.challengeEndpoint),
              CrossOriginRedirectGuard.isSameOrigin(wire.challengeEndpoint, address.baseURL),
              let root = SiteURLs.directory(address.baseURL),
              SiteURLs.isPage(wire.challengeEndpoint, of: root)
        else { return nil }
        return OrganizationAttestation(mode: wire.mode, challengeUrl: wire.challengeEndpoint)
    }

    /// Maps the wire disclaimer to the domain type, keeping the operator's
    /// own words unchanged. Dropped when the base (German) text or the
    /// version is empty; an empty English text falls back to German, the
    /// same rule the plugin applies server-side.
    private static func disclaimer(
        from wire: DiscoveryPayload.Instance.Disclaimer?
    ) -> OrganizationDisclaimer? {
        guard let wire else { return nil }
        let version = wire.version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            wire.de.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
            version.isEmpty == false
        else { return nil }
        let en = wire.en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? wire.de : wire.en
        return OrganizationDisclaimer(de: wire.de, en: en, version: version)
    }

    private static func withTrailingSlash(_ url: URL) -> URL {
        url.absoluteString.hasSuffix("/") ? url : url.appendingPathComponent("")
    }

    private struct VersionProbe: Decodable {
        let payloadVersion: Int
    }
}
