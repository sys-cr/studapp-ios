//
//  MensaProvider.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Per-institution mensa data source descriptor on the org record.
//
//  Capability-driven, like everything else: the org record declares where
//  canteen data comes from. The client never scrapes raw HTML – it consumes
//  either the OpenMensa JSON API directly or, deferred, a backend proxy that
//  returns the same normalized shape.
//

import Foundation

/// Where an institution's mensa data comes from.
///
/// - `openmensa` → structured day card + week view via the OpenMensa API.
/// - `link` → no structured feed; an "Open menu" web-bridge tile.
/// - `none` → no mensa surface at all (not even in the widget catalogue).
public struct MensaProvider: Hashable, Sendable, Codable {
    /// Provider kind. Unknown wire values decode to `none` so a future
    /// server-side kind never crashes an older client.
    public enum Kind: String, Sendable, Codable {
        case openmensa
        case link
        case none
    }

    /// The resolved provider kind.
    public let kind: Kind

    /// OpenMensa canteen IDs of *this institution's* locations. Only meaningful
    /// for `Kind/openmensa`. The first entry is the default favourite /
    /// carousel start page. Empty for `link`/`none`.
    public let canteenIds: [Int]

    /// Web speise-plan URL. Only meaningful for `Kind/link`. Validated to
    /// https + no-credentials by ``ExternalLinkSanitizer`` before use.
    public let url: URL?

    /// Creates a mensa provider configuration.
    public init(kind: Kind, canteenIds: [Int] = [], url: URL? = nil) {
        self.kind = kind
        self.canteenIds = canteenIds
        self.url = url
    }

    // MARK: - Tolerant decode

    private enum CodingKeys: String, CodingKey {
        case kind, canteenIds, url
    }

    /// Tolerant decoder: an unknown `kind` degrades to `Kind/none` instead
    /// of throwing, and missing `canteenIds`/`url` default to empty/nil.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawKind = try container.decodeIfPresent(String.self, forKey: .kind) ?? "none"
        self.kind = Kind(rawValue: rawKind) ?? .none
        self.canteenIds = try container.decodeIfPresent([Int].self, forKey: .canteenIds) ?? []
        self.url = try container.decodeIfPresent(URL.self, forKey: .url)
    }

    // MARK: - Convenience

    /// `true` when this provider yields a usable structured day card, i.e.
    /// `openmensa` with at least one canteen ID.
    public var hasStructuredFeed: Bool {
        self.kind == .openmensa && !self.canteenIds.isEmpty
    }

    /// `true` when this provider should surface *any* mensa UI at all.
    /// Gated additionally on ``MensaCapability``.
    /// `none` (or `openmensa` without canteens, or `link` without URL) → no UI.
    public var isPresentable: Bool {
        switch self.kind {
        case .openmensa: !self.canteenIds.isEmpty
        case .link: self.url != nil
        case .none: false
        }
    }
}

/// Whether the mensa exists for an institution.
public enum MensaCapability {
    /// Feature key in the institution's registry record.
    public static let featureKey = "mensa"

    /// `true` when the registry lists the mensa for the institution. Without
    /// it there is no tile and no OpenMensa request, even when `links.mensa`
    /// is set.
    public static func isEnabled(for organization: Organization) -> Bool {
        organization.hasFeature(self.featureKey)
    }
}
