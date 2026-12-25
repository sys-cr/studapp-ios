//
//  Canteen.swift
//  StudIpCore / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Static metadata of an OpenMensa canteen (name, city).
//
//  Used to label the location carousel: the org record only carries canteen
//  IDs, so the human name is fetched once per location from the canteens
//  endpoint. Public data, no PII.
//

import Foundation

/// A canteen's static metadata.
public struct Canteen: Hashable, Sendable, Identifiable, Codable {
    /// OpenMensa canteen id.
    public let id: Int

    /// Display name, e.g. `"Hauptmensa Musterstadt"`. Source language of the feed.
    public let name: String

    /// City the canteen is in, if the feed supplies it.
    public let city: String?

    /// Creates a canteen.
    public init(id: Int, name: String, city: String? = nil) {
        self.id = id
        self.name = name
        self.city = city
    }
}
