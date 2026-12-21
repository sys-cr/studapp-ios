//
//  MensaPreferenceRepositoryTests.swift
//  StudIpPlatformTests / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpPlatform
import XCTest

final class MensaPreferenceRepositoryTests: XCTestCase {
    private var defaults: UserDefaults!
    private var repo: MensaPreferenceRepository!
    private let account = "acct-abc"

    override func setUp() {
        super.setUp()
        self.defaults = UserDefaults(suiteName: "MensaPrefTests-\(UUID().uuidString)")
        self.repo = MensaPreferenceRepository(defaults: self.defaults)
    }

    func test_favorite_nilWhenUnset_noDefault() {
        // No default favourite: an unset preference stays nil so the carousel
        // opens on the first location without lighting the favourite star. The
        // canteen-ID order is a display order, not a preference.
        XCTAssertNil(self.repo.favoriteCanteenId(accountHash: self.account, available: [6, 7, 8]))
    }

    func test_favorite_persistsAndReads() {
        self.repo.setFavoriteCanteenId(7, accountHash: self.account)
        XCTAssertEqual(self.repo.favoriteCanteenId(accountHash: self.account, available: [6, 7, 8]), 7)
    }

    func test_favorite_ignoresStoredWhenNoLongerAvailable() {
        self.repo.setFavoriteCanteenId(99, accountHash: self.account)
        // 99 is no longer one of the org's canteens → no favourite (not first).
        XCTAssertNil(self.repo.favoriteCanteenId(accountHash: self.account, available: [6, 7]))
    }

    func test_favorite_nilWhenNoCanteens() {
        XCTAssertNil(self.repo.favoriteCanteenId(accountHash: self.account, available: []))
    }

    func test_favorite_isolatedPerAccount() {
        self.repo.setFavoriteCanteenId(8, accountHash: "other")
        // This account never set a favourite → nil, unaffected by "other".
        XCTAssertNil(self.repo.favoriteCanteenId(accountHash: self.account, available: [6, 7, 8]))
    }
}
