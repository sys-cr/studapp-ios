//
//  StudAppHeaderActionMenuTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The header action menu is the trailing-slot affordance on every
//  unified nav bar – one stable identifier reused across all tabs and
//  push details. XCUITest scripts target that identifier; renaming it
//  would silently break every test that drives the chrome.
//
//  This test is intentionally trivial – its job is to catch the rename,
//  not to exercise the view.
//

@testable import StudIpUI
import XCTest

final class StudAppHeaderActionMenuTests: XCTestCase {
    func test_identifier_isStable() {
        XCTAssertEqual(StudAppHeaderActionMenuID.identifier, "navbar.action_menu")
    }
}
