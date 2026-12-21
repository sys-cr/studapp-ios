//
//  OrganizationDisclaimer.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The notice an operator configured for its instance (e.g. that the app
//  is a third-party application): the same text the web connect dialog
//  shows. The app displays it once after connecting and lets the person
//  confirm it; a changed `version` re-shows it. The text is the operator's
//  own words and is shown unchanged – only the device language picks
//  between the German and English variant.
//

import Foundation

/// The operator notice from the instance's discovery.
public struct OrganizationDisclaimer: Hashable, Sendable, Codable {
    /// German text.
    public let de: String
    /// English text (the server falls it back to `de` when the operator
    /// left it empty).
    public let en: String
    /// Marker that changes whenever the operator edits one of the texts
    /// (a short hex prefix of a hash). The app stores it per site and
    /// re-shows the notice once it differs.
    public let version: String

    /// Creates a disclaimer record.
    public init(de: String, en: String, version: String) {
        self.de = de
        self.en = en
        self.version = version
    }

    /// The text for the device language: a code that begins with `en`
    /// (case-insensitive) gets the English variant, every other the German.
    public func text(forLanguageCode languageCode: String) -> String {
        languageCode.lowercased().hasPrefix("en") ? self.en : self.de
    }
}

/// A notice the app still has to show and have confirmed for a site.
public struct PendingDisclaimer: Equatable, Sendable, Identifiable {
    /// Site the notice belongs to (``Organization/id``).
    public let orgId: String
    /// The ``OrganizationDisclaimer/version`` to store once confirmed.
    public let version: String
    /// The already language-picked text to show, the operator's own words.
    public let text: String

    /// Stable identity per (site, version) so a SwiftUI cover re-presents
    /// when the operator changed the text.
    public var id: String {
        "\(self.orgId)::\(self.version)"
    }

    /// Creates a pending notice.
    public init(orgId: String, version: String, text: String) {
        self.orgId = orgId
        self.version = version
        self.text = text
    }
}

/// Decides whether the app must show an operator notice after connecting.
///
/// Pure logic, so the rule is unit-tested without a store or a view: a
/// site that announces a disclaimer whose `version` is not the one already
/// confirmed for that site yields a ``PendingDisclaimer``; anything else
/// yields `nil`.
public enum DisclaimerGate {
    /// The notice to show once, or `nil` when there is nothing to show
    /// (no disclaimer announced, or its version is already confirmed).
    ///
    /// - Parameters:
    ///   - organization: the connected site's snapshot.
    ///   - confirmedVersion: the version the person last confirmed for
    ///     this site, or `nil` when they confirmed none.
    ///   - languageCode: the device language (e.g. `"en-US"`, `"de"`).
    public static func pending(
        for organization: Organization,
        confirmedVersion: String?,
        languageCode: String
    ) -> PendingDisclaimer? {
        guard let disclaimer = organization.disclaimer else { return nil }
        guard disclaimer.version != confirmedVersion else { return nil }
        return PendingDisclaimer(
            orgId: organization.id,
            version: disclaimer.version,
            text: disclaimer.text(forLanguageCode: languageCode)
        )
    }
}
