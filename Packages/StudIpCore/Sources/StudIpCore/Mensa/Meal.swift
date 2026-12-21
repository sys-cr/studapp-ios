//
//  Meal.swift
//  StudIpCore / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  One canteen dish from the OpenMensa API.
//
//  Normalized domain shape – the client consumes JSON only, never scraped
//  HTML. `prices` is deliberately an open map, not a fixed struct: each
//  canteen exposes a different, partial set of price keys (`students`,
//  `employees`, `pupils`, `others`) and individual values can even be `null`
//  (observed: `"pupils": null` at Hannover Hauptmensa). A `null` or missing
//  key is treated as "no price", never as an error.
//

import Foundation

/// A single dish on a canteen's day menu.
public struct Meal: Hashable, Sendable, Identifiable, Codable {
    /// OpenMensa meal id (stable within a canteen/day).
    public let id: Int

    /// Dish name, in the feed's source language (not localized by us).
    public let name: String

    /// Free-form category as the canteen labels it (e.g. `"VEGAN"`,
    /// `"SÜSSE ECKE"`). May be empty.
    public let category: String

    /// Diet / quality / allergen notes from the feed (e.g. `"vegan"`,
    /// `"Milch und Milcherzeugnisse"`). Source language, unfiltered.
    public let notes: [String]

    /// Available prices keyed by audience (`students`, `employees`, …). Only
    /// keys the feed actually supplies with a non-null value are present.
    public let prices: [String: Double]

    /// Creates a meal.
    public init(id: Int, name: String, category: String, notes: [String], prices: [String: Double]) {
        self.id = id
        self.name = name
        self.category = category
        self.notes = notes
        self.prices = prices
    }

    // MARK: - Convenience accessors

    /// Student price, if the feed supplies one.
    public var studentPrice: Double? {
        self.prices["students"]
    }

    /// Employee price, if the feed supplies one.
    public var employeePrice: Double? {
        self.prices["employees"]
    }

    /// The OpenMensa price tiers in display order: students, employees,
    /// pupils, others.
    public static let priceTiers = ["students", "employees", "pupils", "others"]

    /// The tiers a compact view shows: students and employees.
    public static let compactPriceTiers = ["students", "employees"]

    /// The supplied prices of `tiers`, in that order; a tier the feed left
    /// out or sent as `null` is skipped.
    public func suppliedPrices(in tiers: [String] = Meal.priceTiers) -> [(tier: String, price: Double)] {
        tiers.compactMap { tier in self.prices[tier].map { (tier, $0) } }
    }

    /// Counter-name fragments that mark cafe goods. Matched as substrings
    /// against the folded category, so German compounds are covered
    /// (`Laugengebäck` → `laugen`, `gebaeck`).
    ///
    /// Deliberately without "kuchen": it would also match `Pfannkuchen`.
    /// `Kuchen und Gebäck` is caught by `gebaeck` anyway, and a bare cake
    /// counter elsewhere is exactly the harmless over-inclusion below.
    private static let cafeCounters = [
        "broetchen", "brotchen", "gebaeck", "geback", "backwaren",
        "snack", "bagel", "croissant", "laugen", "getraenk", "getrank", "kaffee"
    ]

    /// True for a dish of the lunch offering (main courses and the dessert),
    /// false for cafe goods – bread rolls, cake, pastries, snacks.
    ///
    /// Decided on the serving counter the dish belongs to (``category``), not
    /// on its price. Hannover runs its lunch over PASTA & FRIENDS,
    /// FLEISCH & MEER, VEGGIE & VEGAN, EVERGREENS, QUERBEET and SÜSSE ECKE,
    /// and its cafe goods over Brötchen, Kuchen und Gebäck, Snacks, Bagels,
    /// Laugengebäck and Croissants – the counter says what a thing is, the
    /// price only correlates.
    ///
    /// A blocklist rather than a list of known lunch counters, because the
    /// counter names are free text per canteen: an unknown name is a dish we
    /// have never seen, and showing one item too many is the lesser mistake
    /// against "show every main course".
    public var isLunchDish: Bool {
        let counter = self.category.foldedForMatching
        return !Self.cafeCounters.contains { counter.contains($0) }
    }
}

private extension String {
    /// Lowercased with German umlauts spelled out, for accent-blind matching.
    var foldedForMatching: String {
        self.lowercased()
            .replacingOccurrences(of: "ä", with: "ae")
            .replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue")
            .replacingOccurrences(of: "ß", with: "ss")
    }
}
