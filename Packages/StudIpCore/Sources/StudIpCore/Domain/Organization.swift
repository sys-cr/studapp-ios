//
//  Organization.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Domain model of a Stud.IP institution.
//

import Foundation

/// An institution known to the app's org directory.
///
/// Represented as a platform-neutral domain struct with Swift-native types
/// (URL instead of String, Set<String> instead of a list). The
/// org-directory client performs the mapping between its source format
/// and this domain type.
///
/// **Tenant isolation**: exactly one `Organization` per login session.
/// `id` is the stable slug (e.g. `"nord"`, `"tu-sued"`, `"dev"`); it
/// never changes retroactively because iOS clients use it as a foreign
/// key to stored OAuth2 tokens.
///
/// **Capability detection** (`Adaptability over Uniformity`): instead of
/// hardcoded institution specifics, every feature module checks via
/// hasFeature(_:) whether the respective JSON:API resource is active.
public struct Organization: Hashable, Sendable, Codable, Identifiable {
    // MARK: - Identification

    /// Stable slug, e.g. `"nord"`. Used as foreign key in OAuth2 token storage.
    public let id: String

    // MARK: - Display

    /// Full institution name.
    public let title: String

    /// Short name, max. 20 characters. Shown next to the title in the org picker.
    public let shortTitle: String

    // MARK: - JSON:API

    /// Base URL including `/jsonapi.php/v1/` with trailing slash.
    public let jsonApiBaseUrl: URL

    /// Stud.IP version, e.g. `"6.2.0"`. Used for capability detection
    /// against older versions (graceful degrade).
    public let studipVersion: String

    /// JSON:API resources this Stud.IP instance has enabled.
    /// Minimum set: `["courses","semesters","news","events","folders","file-refs","users"]`.
    public let features: Set<String>

    /// Feature ids the site's discovery announced as switched off
    /// (`false`). Empty when the site named none, or for a record without
    /// discovery data; a feature missing here is not switched off.
    public let switchedOffFeatures: Set<String>

    // MARK: - OAuth 2.0 (public client + PKCE)

    /// Authorize endpoint (https, see ``OrganizationURLPolicy``).
    public let oauth2AuthorizeUrl: URL

    /// Token endpoint.
    public let oauth2TokenUrl: URL

    /// Public client ID (no secret in the binary).
    public let oauth2ClientId: String

    /// Custom URL scheme redirect; the app uses `de.studapp2.open:/oauth2/callback` for every organization.
    public let oauth2RedirectUri: String

    /// Default: `["openid", "profile", "email"]` plus optional Stud.IP scopes.
    public let oauth2Scopes: [String]

    /// Optional RFC 7009 revocation endpoint from the site's discovery.
    /// When set, logout revokes the refresh token best-effort. `nil` for a
    /// site that names none and for older records.
    public let oauth2RevocationUrl: URL?

    // MARK: - Theming

    /// Optional: asset name of an institution logo.
    public let iconAssetName: String?

    /// Optional: hex color code (without `#`) for the brand accent.
    public let accentColorHex: String?

    /// Optional: the institution's logo from the discovery's `branding`
    /// block (https, no credentials). Shown only when it loads from the
    /// instance's own host; `nil` keeps the generic institution symbol.
    public let logoUrl: URL?

    /// Optional: support email of the institution.
    public let supportEmail: String?

    /// Optional: the institution's public website (homepage). The Stud.IP web
    /// root is ``studIpWebUrl``. Used as the ``primaryHost`` allowlist anchor and
    /// as the Stud.IP-web deeplink fallback (via ``studIpWebRoot``) for org
    /// records without ``studIpWebUrl``.
    public let webHomeUrl: URL?

    /// Optional: web root of the institution's local Stud.IP
    /// (`<scheme>://<host>/`). Drives the "Open in Stud.IP web" course
    /// deeplinks. `nil` on older org records → callers fall back to
    /// ``webHomeUrl`` through ``studIpWebRoot``. Additive, optional field.
    public let studIpWebUrl: URL?

    // MARK: - Institution personalisation (campus links + mensa)

    /// Maintainer-curated, typed external links (campus management, homepage,
    /// library …). Empty when the institution has none. Validated before use
    /// by ``ExternalLinkSanitizer``. Additive, optional field.
    public let externalLinks: [ExternalLink]

    /// Optional mensa data-source descriptor. `nil` (or ``MensaProvider/Kind/none``)
    /// → no mensa surface. Additive, optional field.
    public let mensaProvider: MensaProvider?

    /// Server-configurable polling intervals (seconds); `nil` means the app
    /// defaults apply. Additive/optional – older org records omit it.
    public let pollIntervals: OrganizationPollIntervals?

    /// Earliest interval in minutes between two background refreshes the
    /// site asks for (discovery `sync.backgroundIntervalMinutes`, at least
    /// 15); `nil` means the app default applies.
    public let backgroundSyncIntervalMinutes: Int?

    /// The operator notice the site announced (discovery
    /// `instance.disclaimer`): shown once after connecting and confirmed,
    /// re-shown when its version changes. `nil` when the operator
    /// configured none, and for older org records. Additive, optional.
    public let disclaimer: OrganizationDisclaimer?

    /// The app check the site announced (discovery `attestation`); `nil`
    /// when it is off, and for older org records. Additive, optional.
    public let attestation: OrganizationAttestation?

    // MARK: - Init

    /// Creates an organization record.
    public init(
        id: String,
        title: String,
        shortTitle: String,
        jsonApiBaseUrl: URL,
        oauth2AuthorizeUrl: URL,
        oauth2TokenUrl: URL,
        oauth2ClientId: String,
        oauth2RedirectUri: String,
        oauth2Scopes: [String],
        studipVersion: String,
        features: Set<String>,
        switchedOffFeatures: Set<String> = [],
        iconAssetName: String? = nil,
        accentColorHex: String? = nil,
        supportEmail: String? = nil,
        webHomeUrl: URL? = nil,
        studIpWebUrl: URL? = nil,
        externalLinks: [ExternalLink] = [],
        mensaProvider: MensaProvider? = nil,
        pollIntervals: OrganizationPollIntervals? = nil,
        oauth2RevocationUrl: URL? = nil,
        logoUrl: URL? = nil,
        backgroundSyncIntervalMinutes: Int? = nil,
        disclaimer: OrganizationDisclaimer? = nil,
        attestation: OrganizationAttestation? = nil
    ) {
        self.id = id
        self.title = title
        self.shortTitle = shortTitle
        self.jsonApiBaseUrl = jsonApiBaseUrl
        self.oauth2AuthorizeUrl = oauth2AuthorizeUrl
        self.oauth2TokenUrl = oauth2TokenUrl
        self.oauth2ClientId = oauth2ClientId
        self.oauth2RedirectUri = oauth2RedirectUri
        self.oauth2Scopes = oauth2Scopes
        self.studipVersion = studipVersion
        self.features = features
        self.switchedOffFeatures = switchedOffFeatures
        self.iconAssetName = iconAssetName
        self.accentColorHex = accentColorHex
        self.supportEmail = supportEmail
        self.webHomeUrl = webHomeUrl
        self.studIpWebUrl = studIpWebUrl
        self.externalLinks = externalLinks
        self.mensaProvider = mensaProvider
        self.pollIntervals = pollIntervals
        self.oauth2RevocationUrl = oauth2RevocationUrl
        self.logoUrl = logoUrl
        self.backgroundSyncIntervalMinutes = backgroundSyncIntervalMinutes
        self.disclaimer = disclaimer
        self.attestation = attestation
    }

    /// The institution's own host used as the allowlist anchor for external
    /// links and mensa `link` URLs (``ExternalLinkSanitizer``). Prefers the
    /// web home host, falling back to the JSON:API host.
    public var primaryHost: String {
        self.webHomeUrl?.host ?? self.jsonApiBaseUrl.host ?? ""
    }

    /// The Stud.IP web root to use for course deeplinks ("Open in Stud.IP
    /// web"): the dedicated ``studIpWebUrl`` when present, otherwise
    /// ``webHomeUrl`` (older org records that predate the split of the public
    /// homepage from the Stud.IP web root). `nil` only when neither is set –
    /// callers then hide the deeplink rather than point at a broken URL.
    public var studIpWebRoot: URL? {
        self.studIpWebUrl ?? self.webHomeUrl
    }

    // MARK: - Capability check

    /// Checks whether the institution has a specific JSON:API resource enabled.
    ///
    /// Feature modules use this to show/hide UI elements instead of adding
    /// institution-specific branches (`Adaptability over Uniformity`).
    ///
    /// - Parameter feature: JSON:API resource name, e.g. `"courses"`,
    ///   `"file-refs"`, `"forum"`. Match is case-sensitive.
    /// - Returns: `true` if the resource is present in the `features` set.
    public func hasFeature(_ feature: String) -> Bool {
        self.features.contains(feature)
    }

    /// Whether the site's discovery announced `feature` as switched off.
    /// `false` for a feature the site does not name, so an older plugin or
    /// a record without discovery data keeps the app's own default.
    public func isFeatureSwitchedOff(_ feature: String) -> Bool {
        self.switchedOffFeatures.contains(feature)
    }
}

/// Polling intervals an institution may set for its clients (seconds).
///
/// Every value is optional and validated on the client
/// (see ``BlubberPollIntervals``); unknown keys are ignored so the record
/// can grow without breaking older apps.
public struct OrganizationPollIntervals: Hashable, Sendable, Codable {
    /// Interval while a Blubber channel is open in the foreground.
    public let blubberChannelSeconds: Int?
    /// Interval while the Blubber conversation list is in the foreground.
    public let blubberListSeconds: Int?
    /// Longest interval polling backs off to while polls keep failing.
    public let blubberMaxBackoffSeconds: Int?

    /// Creates the record.
    public init(
        blubberChannelSeconds: Int? = nil,
        blubberListSeconds: Int? = nil,
        blubberMaxBackoffSeconds: Int? = nil
    ) {
        self.blubberChannelSeconds = blubberChannelSeconds
        self.blubberListSeconds = blubberListSeconds
        self.blubberMaxBackoffSeconds = blubberMaxBackoffSeconds
    }
}
