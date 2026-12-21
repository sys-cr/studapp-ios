//
//  MensaDayMenu.swift
//  StudIpCore / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A canteen's menu for one day.
//
//  Distinguishes the three non-error display states the UI must show:
//  open with dishes, closed, and open-but-no-plan – the latter two are
//  *not* error states (graceful empty states).
//

import Foundation

/// The resolved menu of one canteen on one day.
public struct MensaDayMenu: Hashable, Sendable {
    /// OpenMensa canteen id this menu belongs to.
    public let canteenId: Int

    /// The day (start-of-day in the resolving calendar) this menu covers.
    public let date: Date

    /// `true` when the canteen is closed that day (`day.closed == true`).
    public let closed: Bool

    /// Dishes for the day. Empty when closed or when no plan exists yet.
    public let meals: [Meal]

    /// When the data was fetched, set only when an outdated copy is served
    /// because OpenMensa could not be reached. `nil` for current data.
    public let staleAsOf: Date?

    /// Creates a day menu.
    public init(canteenId: Int, date: Date, closed: Bool, meals: [Meal], staleAsOf: Date? = nil) {
        self.canteenId = canteenId
        self.date = date
        self.closed = closed
        self.meals = meals
        self.staleAsOf = staleAsOf
    }

    /// Display state derived from `closed` + `meals` – the single source of
    /// truth for which UI variant to render.
    public enum State: Hashable, Sendable {
        /// Open with at least one dish.
        case open([Meal])
        /// Canteen closed that day.
        case closed
        /// Open (or unknown) but no menu published – empty state, not an error.
        case noPlan
    }

    /// The lunch offering: every main course plus the dessert. Cafe goods
    /// (bread rolls, cake, snacks) are dropped – a menu is read to decide what
    /// to have for lunch, and the cafe locations list up to 167 filled rolls a
    /// day, which buries any actual dish.
    public var dishes: [Meal] {
        self.meals.filter(\.isLunchDish)
    }

    /// Maps `closed`/`dishes` onto the three display states.
    ///
    /// A location serving nothing but cafe goods resolves to ``State/noPlan``:
    /// reporting "no menu" is the honest answer to "what is there for lunch",
    /// and far more useful than the pastry list.
    public var state: State {
        if self.closed { return .closed }
        let dishes = self.dishes
        return dishes.isEmpty ? .noPlan : .open(dishes)
    }
}
