//
//  ExternalLink.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Typed external link carried on the org record.
//
//  Each institution curates a small, typed list of off-platform jump-offs
//  that do not come from the Stud.IP JSON:API: a deep link into the campus
//  management system (HISinOne/CampusNet), the institution homepage, the
//  library, IT help, the mensa web page, etc.
//
//  Maintainer-curated, never user-entered → small injection surface. Edge
//  validation (https-only, domain allowlist, no PII) lives in
//  `ExternalLinkSanitizer`; this type only models the shape.
//

import Foundation

/// Category of an ``ExternalLink``. Drives the default label and SF Symbol
/// when the org record does not provide its own.
///
/// The raw value is the wire format (camelCase) used in the org record
/// payload. Unknown wire values are **dropped** during
/// decode (see ``Organization`` decoding) rather than throwing – a future
/// server-side type must never crash an older client.
public enum ExternalLinkType: String, Sendable, Codable, CaseIterable {
    /// Campus management / exam administration (HISinOne, CampusNet, QIS …).
    case campusManagement
    /// Official institution homepage.
    case homepage
    /// Mensa / canteen web page. Suppressed when a ``MensaProvider`` is set
    /// (the structured provider takes precedence).
    case mensa
    /// University library / catalogue.
    case library
    /// IT support / help desk.
    case itHelp
    /// The institution's privacy policy (`privacy_policy_url` in app-connect).
    /// Shown on the privacy screen, not in the link list; absent → no link.
    case privacyPolicy
    /// Anything else the maintainer wants to surface.
    case other
}

/// One typed, maintainer-curated external link on an ``Organization``.
///
/// Rendered in the "Meine Hochschule" settings section and, optionally, as a
/// managed home widget. Opened through the in-app web bridge.
public struct ExternalLink: Hashable, Sendable, Codable, Identifiable {
    /// Stable identity for SwiftUI `ForEach` – type + absolute URL. Two links
    /// of the same type to the same URL are considered identical.
    public var id: String {
        "\(self.type.rawValue)|\(self.url.absoluteString)"
    }

    /// Category – determines default label/icon.
    public let type: ExternalLinkType

    /// Optional override label. When `nil`, the UI falls back to a localized
    /// default for the ``type`` (only `campusManagement` and `homepage` have
    /// guaranteed defaults; `other` should always carry a label).
    public let label: String?

    /// Target URL. Validated to https + org-domain allowlist by
    /// ``ExternalLinkSanitizer`` before it is ever opened.
    public let url: URL

    /// Optional SF Symbol name override. When `nil`, the UI uses a default
    /// symbol for the ``type``.
    public let icon: String?

    /// Creates an external link.
    public init(type: ExternalLinkType, label: String? = nil, url: URL, icon: String? = nil) {
        self.type = type
        self.label = label
        self.url = url
        self.icon = icon
    }
}
