//
//  MensaMealRowTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import StudIpCore
@testable import StudIpUI
import XCTest

final class MensaMealRowTests: XCTestCase {
    /// Allergens are among the notes; the row must speak all of them, also
    /// those the widget only counts.
    @MainActor
    func test_spokenText_namesCategoryAndEveryNote() {
        let notes = ["vegetarisch", "Gluten", "Milch", "Erdnüsse", "Sellerie"]
        let meal = Meal(id: 1, name: "Curry", category: "Hauptgericht", notes: notes, prices: [:])
        for showsEverything in [true, false] {
            XCTAssertEqual(
                MensaMealRow(meal: meal, showsEverything: showsEverything).a11yLabel,
                "Curry, Hauptgericht, vegetarisch, Gluten, Milch, Erdnüsse, Sellerie"
            )
        }
    }
}
