//
//  MensaFavoriteTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The star of the mensa tile: marking a location as favourite fills the
//  star at once and opens the tile on that location next time.
//

import Observation
import os
@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class MensaFavoriteTests: XCTestCase {
    private let defaults = UserDefaults(suiteName: "mensa-favorite-tests") ?? .standard

    override func setUp() {
        super.setUp()
        self.defaults.removePersistentDomain(forName: "mensa-favorite-tests")
    }

    private func makeModel() -> MensaWidgetModel {
        MensaWidgetModel(
            provider: MockMensaDataProvider(),
            canteenIds: [6, 7],
            accountScope: "test",
            prefs: MensaPreferenceRepository(defaults: self.defaults)
        )
    }

    func test_markingAFavourite_redrawsTheStar() {
        let model = self.makeModel()
        model.goToNextPage()
        XCTAssertFalse(model.isCurrentFavorite)

        let redrawn = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = model.isCurrentFavorite
        } onChange: {
            redrawn.withLock { $0 = true }
        }
        model.markCurrentAsFavorite()

        XCTAssertTrue(redrawn.withLock { $0 })
        XCTAssertTrue(model.isCurrentFavorite)
    }

    func test_theFavourite_opensFirstNextTime() {
        let model = self.makeModel()
        model.goToNextPage()
        model.markCurrentAsFavorite()

        let reopened = self.makeModel()
        XCTAssertEqual(reopened.currentCanteenId, 7)
        XCTAssertTrue(reopened.isCurrentFavorite)
    }
}
