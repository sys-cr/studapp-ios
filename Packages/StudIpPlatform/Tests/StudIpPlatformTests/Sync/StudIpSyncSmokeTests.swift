//
//  StudIpSyncSmokeTests.swift
//  StudIpSyncTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Smoke tests for the sync module.
//

@testable import StudIpPlatform
import XCTest

final class StudIpSyncSmokeTests: XCTestCase {
    /// The module loads and exposes a non-empty version constant.
    func test_versionExposed() {
        XCTAssertFalse(StudIpSync.version.isEmpty)
        XCTAssertTrue(StudIpSync.version.hasPrefix("0.1"))
    }
}
