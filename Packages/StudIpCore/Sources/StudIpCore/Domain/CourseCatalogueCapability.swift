//
//  CourseCatalogueCapability.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Whether the course catalogue (search and browse tree) is offered.
//  `courseCatalogue` is a plain flag in the app-connect discovery. The
//  catalogue reads the core JSON:API only, so it stays on unless the site
//  switches it off explicitly: a site whose discovery names no
//  `courseCatalogue` – an older plugin, or a record without discovery data –
//  keeps it.
//

import Foundation

/// Whether an institution offers the course catalogue.
public enum CourseCatalogueCapability {
    /// Feature id in the app-connect discovery (contract version 1).
    public static let featureKey = "courseCatalogue"

    /// `false` only when the discovery announced `courseCatalogue` as
    /// `false`; `true` for an unknown organisation.
    public static func isAvailable(for organization: Organization?) -> Bool {
        organization?.isFeatureSwitchedOff(self.featureKey) != true
    }
}
