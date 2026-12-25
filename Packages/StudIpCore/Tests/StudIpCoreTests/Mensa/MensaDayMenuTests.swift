//
//  MensaDayMenuTests.swift
//  StudIpCoreTests / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The three non-error display states (open / closed / no-plan) and the
//  deterministic mock provider used by previews + tests.
//

@testable import StudIpCore
import XCTest

final class MensaDayMenuTests: StudIpTestCase {
    func test_state_open_whenMealsPresentAndNotClosed() {
        let menu = MockMensaDataProvider.sampleOpen()
        guard case let .open(meals) = menu.state else {
            return XCTFail("expected .open")
        }
        XCTAssertEqual(meals.count, 3)
    }

    func test_state_closed_takesPrecedenceOverMeals() {
        let menu = MensaDayMenu(canteenId: 1, date: Date(), closed: true, meals: [
            Meal(id: 1, name: "x", category: "", notes: [], prices: [:])
        ])
        XCTAssertEqual(menu.state, .closed)
    }

    func test_state_noPlan_whenOpenButEmpty() {
        XCTAssertEqual(MockMensaDataProvider.sampleNoPlan().state, .noPlan)
    }

    // MARK: - Lunch filter

    //
    // Decided on the serving counter, not the price. Category names below are
    // the real ones: one canteen's own counters, and the shortened forms
    // OpenMensa actually delivers for those containing an "&"
    // (PASTA & FRIENDS arrives as "FRIENDS").

    /// Same prices on every meal, so only the counter can decide.
    private func meal(_ name: String, _ category: String) -> Meal {
        Meal(
            id: name.hashValue,
            name: name,
            category: category,
            notes: [],
            prices: ["students": 2.00, "others": 2.20]
        )
    }

    func test_lunchFilter_keepsEveryLunchCounter() {
        for counter in [
            "PASTA & FRIENDS", "FLEISCH & MEER", "VEGGIE & VEGAN",
            "EVERGREENS", "QUERBEET", "SÜSSE ECKE"
        ] {
            XCTAssertTrue(self.meal("Gericht", counter).isLunchDish, counter)
        }
    }

    func test_lunchFilter_keepsTheShortenedCounterNamesOpenMensaDelivers() {
        for counter in ["FRIENDS", "MEER", "VEGAN"] {
            XCTAssertTrue(self.meal("Gericht", counter).isLunchDish, counter)
        }
    }

    func test_lunchFilter_dropsTheCafeCounters() {
        for counter in [
            "Brötchen", "Kuchen und Gebäck", "Snacks",
            "Bagels", "Laugengebäck", "Croissants"
        ] {
            XCTAssertFalse(self.meal("Café-Ware", counter).isLunchDish, counter)
        }
    }

    /// Unknown counter names are dishes we have never seen; showing one item
    /// too many beats hiding a main course.
    func test_lunchFilter_keepsUnknownCounters() {
        for counter in ["Klassiker", "Angebot 1", "Tagesgericht", "", "Wok"] {
            XCTAssertTrue(self.meal("Gericht", counter).isLunchDish, counter)
        }
    }

    /// "kuchen" is not a blocked fragment, so a Pfannkuchen counter survives.
    func test_lunchFilter_doesNotMistakeAPancakeCounterForTheCakeCounter() {
        XCTAssertTrue(self.meal("Apfelpfannkuchen", "Pfannkuchen").isLunchDish)
    }

    func test_state_open_exposesOnlyTheDishes() {
        let menu = MensaDayMenu(canteenId: 7, date: Date(), closed: false, meals: [
            self.meal("Baguettebrötchen mit Ei", "Brötchen"),
            self.meal("Hausgemachte Pasta, cremige Tomatensauce", "FRIENDS"),
            self.meal("Amerikaner", "Kuchen und Gebäck"),
            self.meal("Caramell & Cream Dessert", "SÜSSE ECKE")
        ])
        XCTAssertEqual(
            menu.dishes.map(\.name),
            ["Hausgemachte Pasta, cremige Tomatensauce", "Caramell & Cream Dessert"]
        )
        guard case let .open(meals) = menu.state else { return XCTFail("expected .open") }
        XCTAssertEqual(meals.count, 2)
    }

    /// Cafeteria Herrenhausen serves 167 filled rolls and no dish; answering
    /// "what is there for lunch" with that list is worse than saying nothing.
    func test_state_noPlan_forACafeOnlyLocation() {
        let rolls = (0 ..< 167).map { self.meal("Baguettebrötchen \($0)", "Brötchen") }
        let menu = MensaDayMenu(canteenId: 15, date: Date(), closed: false, meals: rolls)
        XCTAssertTrue(menu.dishes.isEmpty)
        XCTAssertEqual(menu.state, .noPlan)
    }
}
