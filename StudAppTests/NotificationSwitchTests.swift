//
//  NotificationSwitchTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A switch must not read "on" while iOS keeps the app from notifying.
//

@testable import StudApp
import XCTest

final class NotificationSwitchTests: XCTestCase {
    func test_permissionWithdrawnInIOSSettings_showsOffAndSaysWhy() {
        let state = NotificationSwitch(isChosen: true, permission: .denied)
        XCTAssertFalse(state.isOn)
        XCTAssertTrue(state.isBlocked)
    }

    func test_allowed_followsTheChoice() {
        XCTAssertTrue(NotificationSwitch(isChosen: true, permission: .allowed).isOn)
        XCTAssertFalse(NotificationSwitch(isChosen: false, permission: .allowed).isOn)
    }

    /// A choice restored from a backup, on a device iOS never asked on.
    func test_neverAsked_showsOffWithoutBlame() {
        let state = NotificationSwitch(isChosen: true, permission: .notAsked)
        XCTAssertFalse(state.isOn)
        XCTAssertFalse(state.isBlocked)
    }

    func test_switchedOff_isNeverBlocked() {
        XCTAssertFalse(NotificationSwitch(isChosen: false, permission: .denied).isBlocked)
    }

    func test_unknownPermission_showsTheChoice() {
        XCTAssertTrue(NotificationSwitch(isChosen: true, permission: nil).isOn)
    }
}
