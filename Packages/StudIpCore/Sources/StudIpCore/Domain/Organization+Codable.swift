//
//  Organization+Codable.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Custom `Decodable` for `Organization`. Two reasons it is not synthesized:
//
//    1. The personalization fields (`externalLinks`, `mensaProvider`) and
//       the later discovery fields (`oauth2RevocationUrl`, `logoUrl`,
//       `backgroundSyncIntervalMinutes`) are additive and optional – older
//       cached payloads omit them and must still decode (additive schema,
//       no migration).
//    2. `externalLinks` is decoded **lossily**: an entry with an unknown
//       `type` (a future server-side link category) is dropped, not thrown.
//
//  Both `init(from:)` and `encode(to:)` are explicit: a synthesized `encode`
//  alongside an explicit `CodingKeys` declared in this *separate* file tripped
//  an LLVM-verifier linkage crash, so the conformance is fully hand-written.
//

import Foundation

public extension Organization {
    private enum CodingKeys: String, CodingKey {
        case id, title, shortTitle, jsonApiBaseUrl
        case oauth2AuthorizeUrl, oauth2TokenUrl, oauth2ClientId, oauth2RedirectUri, oauth2Scopes
        case studipVersion, features, switchedOffFeatures
        case iconAssetName, accentColorHex, supportEmail, webHomeUrl, studIpWebUrl
        case externalLinks, mensaProvider, pollIntervals
        case oauth2RevocationUrl, logoUrl, backgroundSyncIntervalMinutes
        case disclaimer, attestation
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: container.decode(String.self, forKey: .id),
            title: container.decode(String.self, forKey: .title),
            shortTitle: container.decode(String.self, forKey: .shortTitle),
            jsonApiBaseUrl: container.decode(URL.self, forKey: .jsonApiBaseUrl),
            oauth2AuthorizeUrl: container.decode(URL.self, forKey: .oauth2AuthorizeUrl),
            oauth2TokenUrl: container.decode(URL.self, forKey: .oauth2TokenUrl),
            oauth2ClientId: container.decode(String.self, forKey: .oauth2ClientId),
            oauth2RedirectUri: container.decode(String.self, forKey: .oauth2RedirectUri),
            oauth2Scopes: container.decode([String].self, forKey: .oauth2Scopes),
            studipVersion: container.decode(String.self, forKey: .studipVersion),
            features: container.decode(Set<String>.self, forKey: .features),
            switchedOffFeatures: container.decodeIfPresent(Set<String>.self, forKey: .switchedOffFeatures) ?? [],
            iconAssetName: container.decodeIfPresent(String.self, forKey: .iconAssetName),
            accentColorHex: container.decodeIfPresent(String.self, forKey: .accentColorHex),
            supportEmail: container.decodeIfPresent(String.self, forKey: .supportEmail),
            webHomeUrl: container.decodeIfPresent(URL.self, forKey: .webHomeUrl),
            studIpWebUrl: container.decodeIfPresent(URL.self, forKey: .studIpWebUrl),
            externalLinks: Organization.decodeLossyLinks(from: container),
            mensaProvider: container.decodeIfPresent(MensaProvider.self, forKey: .mensaProvider),
            pollIntervals: try? container.decodeIfPresent(OrganizationPollIntervals.self, forKey: .pollIntervals),
            oauth2RevocationUrl: try? container.decodeIfPresent(URL.self, forKey: .oauth2RevocationUrl),
            logoUrl: try? container.decodeIfPresent(URL.self, forKey: .logoUrl),
            backgroundSyncIntervalMinutes: try? container.decodeIfPresent(
                Int.self,
                forKey: .backgroundSyncIntervalMinutes
            ),
            disclaimer: try? container.decodeIfPresent(OrganizationDisclaimer.self, forKey: .disclaimer),
            attestation: try? container.decodeIfPresent(OrganizationAttestation.self, forKey: .attestation)
        )
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(self.id, forKey: .id)
        try container.encode(self.title, forKey: .title)
        try container.encode(self.shortTitle, forKey: .shortTitle)
        try container.encode(self.jsonApiBaseUrl, forKey: .jsonApiBaseUrl)
        try container.encode(self.oauth2AuthorizeUrl, forKey: .oauth2AuthorizeUrl)
        try container.encode(self.oauth2TokenUrl, forKey: .oauth2TokenUrl)
        try container.encode(self.oauth2ClientId, forKey: .oauth2ClientId)
        try container.encode(self.oauth2RedirectUri, forKey: .oauth2RedirectUri)
        try container.encode(self.oauth2Scopes, forKey: .oauth2Scopes)
        try container.encode(self.studipVersion, forKey: .studipVersion)
        try container.encode(self.features, forKey: .features)
        try container.encode(self.switchedOffFeatures, forKey: .switchedOffFeatures)
        try container.encodeIfPresent(self.iconAssetName, forKey: .iconAssetName)
        try container.encodeIfPresent(self.accentColorHex, forKey: .accentColorHex)
        try container.encodeIfPresent(self.supportEmail, forKey: .supportEmail)
        try container.encodeIfPresent(self.webHomeUrl, forKey: .webHomeUrl)
        try container.encodeIfPresent(self.studIpWebUrl, forKey: .studIpWebUrl)
        try container.encode(self.externalLinks, forKey: .externalLinks)
        try container.encodeIfPresent(self.mensaProvider, forKey: .mensaProvider)
        try container.encodeIfPresent(self.pollIntervals, forKey: .pollIntervals)
        try container.encodeIfPresent(self.oauth2RevocationUrl, forKey: .oauth2RevocationUrl)
        try container.encodeIfPresent(self.logoUrl, forKey: .logoUrl)
        try container.encodeIfPresent(self.backgroundSyncIntervalMinutes, forKey: .backgroundSyncIntervalMinutes)
        try container.encodeIfPresent(self.disclaimer, forKey: .disclaimer)
        try container.encodeIfPresent(self.attestation, forKey: .attestation)
    }

    /// Decodes `externalLinks` element-by-element, dropping any entry that
    /// fails (unknown `type`, unparseable `url`). Returns `[]` when the key
    /// is absent.
    private static func decodeLossyLinks(
        from container: KeyedDecodingContainer<CodingKeys>
    ) -> [ExternalLink] {
        guard var unkeyed = try? container.nestedUnkeyedContainer(forKey: .externalLinks) else {
            return []
        }
        var result: [ExternalLink] = []
        if let count = unkeyed.count { result.reserveCapacity(count) }
        while !unkeyed.isAtEnd {
            // `LossyElement` never throws (it swallows the inner failure into
            // `nil`), so each `decode` consumes exactly one array element and
            // the cursor always advances – a malformed entry is simply skipped.
            if let wrapper = try? unkeyed.decode(LossyElement.self), let link = wrapper.value {
                result.append(link)
            }
        }
        return result
    }

    /// Wrapper that turns a per-element decode failure into `nil`.
    private struct LossyElement: Decodable {
        let value: ExternalLink?
        init(from decoder: Decoder) throws {
            self.value = try? ExternalLink(from: decoder)
        }
    }
}
