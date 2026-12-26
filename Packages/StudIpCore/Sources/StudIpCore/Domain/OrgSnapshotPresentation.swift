//
//  OrgSnapshotPresentation.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  "Meine Hochschule" presentation state derived from an org snapshot.
//  Extracted from the tab-shell view so the derivation (link sanitization +
//  mensa-link suppression) is pure and unit-tested here rather than inline in a
//  SwiftUI view.
//

import Foundation

/// The org-derived presentation state the app shell shows in the
/// "Meine Hochschule" settings section and as the optional mensa widget.
public struct OrgSnapshotPresentation: Sendable {
    /// Sanitized institution links (foreign-host links dropped, order preserved,
    /// raw `mensa` link suppressed when a structured provider takes precedence).
    public let hochschulLinks: [ExternalLink]

    /// Structured mensa provider of the org, or `nil` when none is set or the
    /// institution does not list the `mensa` feature.
    public let mensaProvider: MensaProvider?

    /// Support address of the institution's e-learning / Stud.IP service, or
    /// `nil` when the org record carries none or an unusable one.
    public let supportEmail: String?

    /// The institution's privacy policy for the privacy screen, or `nil` when
    /// the institution does not provide one – the link is then hidden.
    public let privacyPolicyURL: URL?

    /// Pure derivation of the presentation state from an org snapshot.
    ///
    /// Sanitizes the org's external links against its own host, suppresses a
    /// raw `mensa` link when a presentable structured provider is set (the
    /// provider then renders the mensa widget instead), and validates the
    /// institution support address before it can reach a `mailto:` URL.
    public static func resolve(from organization: Organization) -> OrgSnapshotPresentation {
        let mensa = MensaCapability.isEnabled(for: organization) ? organization.mensaProvider : nil
        let links = ExternalLinkSanitizer.allowedLinks(
            organization.externalLinks,
            forOrgHost: organization.primaryHost,
            suppressMensa: mensa?.isPresentable ?? false
        )
        return OrgSnapshotPresentation(
            // The privacy policy has its own place on the privacy screen.
            hochschulLinks: links.filter { $0.type != .privacyPolicy },
            mensaProvider: mensa,
            supportEmail: SupportEmailSanitizer.sanitized(organization.supportEmail),
            privacyPolicyURL: links.first { $0.type == .privacyPolicy }?.url
        )
    }
}
