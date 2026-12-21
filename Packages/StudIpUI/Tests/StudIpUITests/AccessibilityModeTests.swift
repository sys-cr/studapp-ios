//
//  AccessibilityModeTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpUI
import SwiftUI
import XCTest

/// The low-barrier mode is only worth a switch if something reads it. It sat in
/// the environment for months with exactly one reference - the line setting it
/// to `.standard` - so a toggle would have changed nothing at all.
final class AccessibilityModeTests: XCTestCase {
    func test_standardMode_leavesTheSystemSettingsAlone() {
        var values = EnvironmentValues()
        values.studAppAccessibilityMode = .standard

        XCTAssertFalse(values.studAppPrefersReducedMotion)
        XCTAssertFalse(values.studAppPrefersOpaqueSurfaces)
        XCTAssertEqual(values.studAppEffectiveContrast, values.colorSchemeContrast)
    }

    func test_lowBarrierMode_forcesAllThree() {
        var values = EnvironmentValues()
        values.studAppAccessibilityMode = .lowBarrier

        XCTAssertTrue(values.studAppPrefersReducedMotion)
        XCTAssertTrue(values.studAppPrefersOpaqueSurfaces)
        XCTAssertEqual(values.studAppEffectiveContrast, .increased)
    }
}
