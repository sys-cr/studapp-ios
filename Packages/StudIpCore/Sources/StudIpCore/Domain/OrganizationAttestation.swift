//
//  OrganizationAttestation.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The app check of a site (discovery block `attestation`, app-connect
//  contract `attestation.md`): the site asks the app to prove that it is
//  the genuine Stud.App when connecting and at every token refresh. The
//  app sends nothing of the kind to a site without the block.
//

import Foundation

/// The app check a site announced.
public struct OrganizationAttestation: Hashable, Sendable, Codable {
    /// How the site treats the proof.
    public enum Mode: String, Hashable, Sendable, Codable {
        /// Checked and counted, never refused; a device without a key may
        /// add one at a refresh.
        case observe
        /// Pairing, browser sign-in and refresh only with a valid proof.
        case enforce
    }

    /// The mode of the site.
    public let mode: Mode
    /// Where the app fetches a one-time challenge (same origin as the site).
    public let challengeUrl: URL

    /// Creates the record.
    public init(mode: Mode, challengeUrl: URL) {
        self.mode = mode
        self.challengeUrl = challengeUrl
    }
}
