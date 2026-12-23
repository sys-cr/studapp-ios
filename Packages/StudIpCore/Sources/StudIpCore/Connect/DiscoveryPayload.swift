//
//  DiscoveryPayload.swift
//  StudIpCore / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Wire model of the discovery answer, payload version 1. Required fields
//  are decoded strictly; every optional block is decoded on its own and
//  dropped when it does not fit, so a bad colour or link never blocks the
//  connection. Unknown fields are ignored by construction.
//

import Foundation

struct DiscoveryPayload: Decodable {
    let instance: Instance
    let oauth2: OAuth2
    let features: Features?
    let pairing: Pairing?
    let branding: Branding?
    let links: Links?
    let pollIntervals: PollIntervals?
    let sync: Sync?
    let attestation: Attestation?

    private enum CodingKeys: String, CodingKey {
        case instance, oauth2, features, pairing, branding, links, pollIntervals, sync, attestation
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.instance = try container.decode(Instance.self, forKey: .instance)
        self.oauth2 = try container.decode(OAuth2.self, forKey: .oauth2)
        self.features = try? container.decodeIfPresent(Features.self, forKey: .features)
        self.pairing = try? container.decodeIfPresent(Pairing.self, forKey: .pairing)
        self.branding = try? container.decodeIfPresent(Branding.self, forKey: .branding)
        self.links = try? container.decodeIfPresent(Links.self, forKey: .links)
        self.pollIntervals = try? container.decodeIfPresent(PollIntervals.self, forKey: .pollIntervals)
        self.sync = try? container.decodeIfPresent(Sync.self, forKey: .sync)
        self.attestation = try? container.decodeIfPresent(Attestation.self, forKey: .attestation)
    }

    /// The app check (`attestation`). An unknown version or mode drops the
    /// block: the app then sends no proof, as for a site without it.
    struct Attestation: Decodable {
        let version: Int
        let mode: OrganizationAttestation.Mode
        let challengeEndpoint: URL
    }

    struct Instance: Decodable {
        let name: String
        let shortName: String?
        let supportEmail: String?
        let baseUrl: URL
        let jsonApiUrl: URL
        let studipVersion: String
        /// The operator notice, decoded on its own: a malformed or partial
        /// `disclaimer` is dropped and never blocks the connection.
        let disclaimer: Disclaimer?

        private enum CodingKeys: String, CodingKey {
            case name, shortName, supportEmail, baseUrl, jsonApiUrl, studipVersion, disclaimer
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.name = try container.decode(String.self, forKey: .name)
            self.shortName = try container.decodeIfPresent(String.self, forKey: .shortName)
            self.supportEmail = try container.decodeIfPresent(String.self, forKey: .supportEmail)
            self.baseUrl = try container.decode(URL.self, forKey: .baseUrl)
            self.jsonApiUrl = try container.decode(URL.self, forKey: .jsonApiUrl)
            self.studipVersion = try container.decode(String.self, forKey: .studipVersion)
            self.disclaimer = try? container.decodeIfPresent(Disclaimer.self, forKey: .disclaimer)
        }

        /// Wire form of `instance.disclaimer`: all three fields required,
        /// so an entry missing one is dropped (decoded as `nil`).
        struct Disclaimer: Decodable {
            let de: String
            let en: String
            let version: String
        }
    }

    struct OAuth2: Decodable {
        let clientId: String
        let authorizationEndpoint: URL
        let tokenEndpoint: URL
        let revocationEndpoint: URL?
        let redirectUri: String?
        let pkce: String
        let scopes: [String]
    }

    /// Feature id → `{ "version": n, … }` or `false`; only the former count.
    /// A feature the app calls by route counts only in the version and at
    /// the route the app speaks (see `routedFeatures`). The ids announced as
    /// `false` are kept apart: the site switched them off, which says more
    /// than a feature it does not name at all.
    struct Features: Decodable {
        let enabled: Set<String>
        let switchedOff: Set<String>

        /// Features whose route the app calls: id → (version, route relative
        /// to the JSON:API base).
        static let routedFeatures: [String: (version: Int, route: String)] = [
            EventPlaceCapability.featureKey: (1, EventPlaceCapability.route),
            IcalKeyCapability.featureKey: (1, IcalKeyCapability.route),
            UserEventsCapability.featureKey: (1, UserEventsCapability.route),
            UserLanguageCapability.featureKey: (1, UserLanguageCapability.route),
            WebLoginCapability.featureKey: (1, WebLoginCapability.route)
        ]

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: AnyKey.self)
            var enabled: Set<String> = []
            var switchedOff: Set<String> = []
            for key in container.allKeys {
                if (try? container.decode(Bool.self, forKey: key)) == false {
                    switchedOff.insert(key.stringValue)
                    continue
                }
                guard let entry = try? container.decode(Entry.self, forKey: key), entry.version >= 1 else { continue }
                if let routed = Self.routedFeatures[key.stringValue],
                   entry.version != routed.version || entry.route != routed.route {
                    continue
                }
                enabled.insert(key.stringValue)
            }
            self.enabled = enabled
            self.switchedOff = switchedOff
        }

        private struct Entry: Decodable {
            let version: Int
            let route: String?
        }
    }

    struct Pairing: Decodable {
        let version: Int
    }

    struct Branding: Decodable {
        let accentColor: String?
        let logoUrl: String?

        private enum CodingKeys: String, CodingKey {
            case accentColor, logoUrl
        }

        /// Each field on its own, so a bad logo does not cost the colour.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.accentColor = try? container.decodeIfPresent(String.self, forKey: .accentColor)
            self.logoUrl = try? container.decodeIfPresent(String.self, forKey: .logoUrl)
        }

        /// The logo address when it is https without credentials
        /// (``ExternalLinkSanitizer/isSafe(_:)``); anything else is dropped.
        var safeLogoUrl: URL? {
            guard let logoUrl, let url = URL(string: logoUrl), ExternalLinkSanitizer.isSafe(url) else { return nil }
            return url
        }

        /// `#RRGGBB` → `RRGGBB`; anything else is dropped.
        var accentColorHex: String? {
            guard let accentColor, accentColor.count == 7, accentColor.first == "#" else { return nil }
            let hex = accentColor.dropFirst()
            return hex.allSatisfy(\.isHexDigit) ? String(hex) : nil
        }
    }

    struct Links: Decodable {
        let externalLinks: [ExternalLink]
        let mensaProvider: MensaProvider?

        private enum CodingKeys: String, CodingKey {
            case external, mensa
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let external = (try? container.decodeIfPresent([Lossy<Link>].self, forKey: .external)) ?? []
            self.externalLinks = external.compactMap { $0.value?.externalLink }
            self.mensaProvider = (try? container.decodeIfPresent(Mensa.self, forKey: .mensa))?.mensaProvider
        }

        private struct Link: Decodable {
            let type: String
            let label: String?
            let url: URL

            var externalLink: ExternalLink? {
                guard let type = ExternalLinkType(rawValue: self.type), url.scheme == "https", url.host != nil
                else { return nil }
                return ExternalLink(type: type, label: self.label, url: self.url)
            }
        }

        private struct Mensa: Decodable {
            let provider: String
            let canteenIds: [Int]?
            let url: URL?

            var mensaProvider: MensaProvider? {
                switch self.provider {
                case "openmensa":
                    guard let ids = self.canteenIds, ids.isEmpty == false,
                          ids.allSatisfy({ $0 >= 0 }) else { return nil }
                    return MensaProvider(kind: .openmensa, canteenIds: ids)
                case "link":
                    guard let url = self.url, url.scheme == "https", url.host != nil else { return nil }
                    return MensaProvider(kind: .link, url: url)
                default:
                    return nil
                }
            }
        }
    }

    /// Seconds within 5…600; values outside are dropped one by one.
    struct PollIntervals: Decodable {
        let blubberChannel: Int?
        let blubberList: Int?
        let blubberMaxBackoff: Int?

        private enum CodingKeys: String, CodingKey {
            case blubberChannel, blubberList, blubberMaxBackoff
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.blubberChannel = Self.bounded(try? container.decodeIfPresent(Int.self, forKey: .blubberChannel))
            self.blubberList = Self.bounded(try? container.decodeIfPresent(Int.self, forKey: .blubberList))
            self.blubberMaxBackoff = Self.bounded(try? container.decodeIfPresent(Int.self, forKey: .blubberMaxBackoff))
        }

        var intervals: OrganizationPollIntervals? {
            guard self.blubberChannel != nil || self.blubberList != nil || self.blubberMaxBackoff != nil else {
                return nil
            }
            return OrganizationPollIntervals(
                blubberChannelSeconds: self.blubberChannel,
                blubberListSeconds: self.blubberList,
                blubberMaxBackoffSeconds: self.blubberMaxBackoff
            )
        }

        private static func bounded(_ seconds: Int?) -> Int? {
            guard let seconds, (5 ... 600).contains(seconds) else { return nil }
            return seconds
        }
    }

    /// Minutes between background refreshes, at least 15; a smaller or
    /// non-integer value is dropped.
    struct Sync: Decodable {
        let backgroundIntervalMinutes: Int?

        private enum CodingKeys: String, CodingKey {
            case backgroundIntervalMinutes
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let minutes = try? container.decodeIfPresent(Int.self, forKey: .backgroundIntervalMinutes)
            self.backgroundIntervalMinutes = minutes.flatMap { $0 >= 15 ? $0 : nil }
        }
    }

    /// Decodes an element or yields `nil`, so one bad entry does not drop
    /// the whole list.
    struct Lossy<Element: Decodable>: Decodable {
        let value: Element?

        init(from decoder: Decoder) throws {
            self.value = try? Element(from: decoder)
        }
    }

    struct AnyKey: CodingKey {
        let stringValue: String
        let intValue: Int? = nil

        init?(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue _: Int) {
            nil
        }
    }
}
