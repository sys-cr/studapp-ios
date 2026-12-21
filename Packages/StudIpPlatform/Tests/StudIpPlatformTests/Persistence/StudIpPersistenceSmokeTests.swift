//
//  StudIpPersistenceSmokeTests.swift
//  StudIpPersistenceTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Smoke tests for the persistence module; the Core Data repository
//  tests live alongside in this folder.
//

@testable import StudIpPlatform
import XCTest

final class StudIpPersistenceSmokeTests: XCTestCase {
    /// The module loads and exposes a non-empty version constant.
    func test_versionExposed() {
        XCTAssertFalse(StudIpPersistence.version.isEmpty)
        XCTAssertTrue(StudIpPersistence.version.hasPrefix("0.1"))
    }
}
