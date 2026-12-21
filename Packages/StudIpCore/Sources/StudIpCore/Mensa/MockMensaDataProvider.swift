//
//  MockMensaDataProvider.swift
//  StudIpCore / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Deterministic in-memory ``MensaDataProviding`` for previews and tests.
//  No networking. Lets the UI exercise every mensa state (open / closed /
//  no-plan / error) without hitting OpenMensa.
//

import Foundation

/// Canned mensa provider. Returns a fixed menu per canteen, or throws a fixed
/// error, so previews and unit tests are deterministic.
public struct MockMensaDataProvider: MensaDataProviding {
    /// Pre-baked menus keyed by canteen id.
    private let menus: [Int: MensaDayMenu]
    /// Pre-baked canteen names keyed by canteen id.
    private let canteens: [Int: Canteen]
    /// When non-nil, every call throws this instead of returning data.
    private let error: MensaError?

    /// Creates a provider with canned menus and canteens, or one that always throws `error`.
    public init(
        menus: [Int: MensaDayMenu] = [:],
        canteens: [Int: Canteen] = [:],
        error: MensaError? = nil
    ) {
        self.menus = menus
        self.canteens = canteens
        self.error = error
    }

    /// Returns the canned menu of the canteen for every day, or an empty open
    /// day when none is set.
    public func menus(canteenId: Int, on days: [Date]) async throws -> [Date: MensaDayMenu] {
        if let error { throw error }
        var result: [Date: MensaDayMenu] = [:]
        for day in days {
            result[day] = self.menus[canteenId]
                ?? MensaDayMenu(canteenId: canteenId, date: day, closed: false, meals: [])
        }
        return result
    }

    /// Returns the canned canteen, or a placeholder named after its ID.
    public func canteen(canteenId: Int) async throws -> Canteen {
        if let error { throw error }
        return self.canteens[canteenId] ?? Canteen(id: canteenId, name: "Mensa \(canteenId)")
    }

    // MARK: - Sample data

    /// A loaded canteen with three dishes covering: full price set, a `null`
    /// price key, and an empty price map.
    public static func sampleOpen(canteenId: Int = 6, on date: Date = Date()) -> MensaDayMenu {
        MensaDayMenu(
            canteenId: canteenId,
            date: date,
            closed: false,
            meals: [
                Meal(
                    id: 1,
                    name: "Linseneintopf mit Bockwurst",
                    category: "FRIENDS",
                    notes: ["enthält Senf", "mit Knoblauch"],
                    prices: ["students": 2.30, "employees": 3.80, "others": 4.60]
                ),
                Meal(
                    id: 2,
                    name: "Gemüse-Curry mit Reis",
                    category: "VEGAN",
                    notes: ["vegan"],
                    prices: ["students": 2.10, "employees": 3.50]
                ),
                Meal(
                    id: 3,
                    name: "Schoko-Pudding",
                    category: "SÜSSE ECKE",
                    notes: [],
                    prices: [:]
                )
            ]
        )
    }

    /// A closed canteen.
    public static func sampleClosed(canteenId: Int = 7, on date: Date = Date()) -> MensaDayMenu {
        MensaDayMenu(canteenId: canteenId, date: date, closed: true, meals: [])
    }

    /// An open canteen with no published plan.
    public static func sampleNoPlan(canteenId: Int = 8, on date: Date = Date()) -> MensaDayMenu {
        MensaDayMenu(canteenId: canteenId, date: date, closed: false, meals: [])
    }

    /// A three-location Hannover provider (open / closed / no-plan) for
    /// previews of the location carousel.
    public static func sampleHannover() -> MockMensaDataProvider {
        MockMensaDataProvider(
            menus: [
                6: self.sampleOpen(canteenId: 6),
                7: self.sampleClosed(canteenId: 7),
                8: self.sampleNoPlan(canteenId: 8)
            ],
            canteens: [
                6: Canteen(id: 6, name: "Hannover Hauptmensa", city: "Hannover"),
                7: Canteen(id: 7, name: "Contine", city: "Hannover"),
                8: Canteen(id: 8, name: "Mensa PZH Garbsen", city: "Garbsen")
            ]
        )
    }
}
