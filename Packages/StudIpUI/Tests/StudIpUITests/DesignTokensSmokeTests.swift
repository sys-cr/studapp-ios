//
//  DesignTokensSmokeTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Smoke tests for DesignTokens – verifies that the 4-pt spacing grid,
//  radii, and course-palette resolution work deterministically.
//  Full snapshot and accessibility tests follow once the org-selection
//  UI lands.
//

@testable import StudIpUI
import SwiftUI
import XCTest

final class DesignTokensSmokeTests: XCTestCase {
    /// 4-pt spacing grid.
    func test_spacing_followsFourPointGrid() {
        XCTAssertEqual(Spacing.xxs, 2)
        XCTAssertEqual(Spacing.xs, 4)
        XCTAssertEqual(Spacing.s, 8)
        XCTAssertEqual(Spacing.m, 12)
        XCTAssertEqual(Spacing.l, 16)
        XCTAssertEqual(Spacing.xl, 24)
        XCTAssertEqual(Spacing.xxl, 32)
        XCTAssertEqual(Spacing.xxxl, 48)
    }

    /// Hit-target minimum matches Apple HIG (44 pt).
    func test_hitTarget_meetsAppleHIG() {
        XCTAssertEqual(HitTarget.minimum, 44, "Apple HIG requires a 44×44 pt minimum")
    }

    /// One course tone per Stud.IP colour group (0–8).
    func test_coursePalette_hasOneTonePerColourGroup() {
        XCTAssertEqual(StudAppColor.coursePalette.count, 9)
    }

    /// Course color resolver is deterministic – same ID, same color.
    func test_courseColor_isDeterministic() {
        let id = "abc-123-def"
        XCTAssertEqual(StudAppColor.colourGroup(forCourseID: id), StudAppColor.colourGroup(forCourseID: id))
        XCTAssertTrue((0 ..< 9).contains(StudAppColor.colourGroup(forCourseID: id)))
    }

    /// Hex string parser accepts RRGGBB with and without `#`.
    func test_colorHexParser_acceptsBothFormats() {
        XCTAssertNotNil(Color(hexString: "#5D3DC0"))
        XCTAssertNotNil(Color(hexString: "5D3DC0"))
    }

    /// Hex string parser rejects invalid input (no force unwrap).
    func test_colorHexParser_rejectsInvalidInput() {
        XCTAssertNil(Color(hexString: "ZZZZZZ"))
        XCTAssertNil(Color(hexString: "abc")) // too short
        XCTAssertNil(Color(hexString: ""))
    }

    /// AccessibilityMode has exactly two values: standard and lowBarrier.
    func test_accessibilityMode_hasStandardAndLowBarrier() {
        XCTAssertEqual(AccessibilityMode.allCases.count, 2)
        XCTAssertTrue(AccessibilityMode.allCases.contains(.standard))
        XCTAssertTrue(AccessibilityMode.allCases.contains(.lowBarrier))
    }

    // MARK: - RGB helper

    /// Hex parser decomposes `#FF0000` correctly to (1, 0, 0).
    func test_rgb_hexParser_decomposesRed() throws {
        let rgb = try XCTUnwrap(RGB(hexString: "#FF0000"))
        XCTAssertEqual(rgb.r, 1.0, accuracy: 0.001)
        XCTAssertEqual(rgb.g, 0.0, accuracy: 0.001)
        XCTAssertEqual(rgb.b, 0.0, accuracy: 0.001)
    }

    /// `lightened(by: 0.5)` mixes halfway toward white – red becomes (1, 0.5, 0.5).
    func test_rgb_lightened_mixesTowardsWhite() {
        let red = RGB(r: 1, g: 0, b: 0)
        let lighter = red.lightened(by: 0.5)
        XCTAssertEqual(lighter.r, 1.0, accuracy: 0.001)
        XCTAssertEqual(lighter.g, 0.5, accuracy: 0.001)
        XCTAssertEqual(lighter.b, 0.5, accuracy: 0.001)
    }

    /// `darkened(by: 0.5)` mixes halfway toward black – red becomes (0.5, 0, 0).
    func test_rgb_darkened_mixesTowardsBlack() {
        let red = RGB(r: 1, g: 0, b: 0)
        let darker = red.darkened(by: 0.5)
        XCTAssertEqual(darker.r, 0.5, accuracy: 0.001)
        XCTAssertEqual(darker.g, 0.0, accuracy: 0.001)
        XCTAssertEqual(darker.b, 0.0, accuracy: 0.001)
    }

    /// `lightened`/`darkened` must not be identity – otherwise this would
    /// be a no-op placeholder.
    func test_rgb_lightened_doesNotReturnSelf() {
        let red = RGB(r: 1, g: 0, b: 0)
        let lighter = red.lightened(by: 0.5)
        XCTAssertNotEqual(
            red,
            lighter,
            "lightened darf nicht self zurückgeben – sonst Regression auf Placeholder-Implementierung"
        )
    }

    /// Fraction is clamped to [0, 1].
    func test_rgb_mixed_clampsFractionAboveOne() {
        let red = RGB(r: 1, g: 0, b: 0)
        let overshoot = red.lightened(by: 2.0)
        // For fraction = 2.0: clamp to 1.0 → pure white
        XCTAssertEqual(overshoot.r, 1.0, accuracy: 0.001)
        XCTAssertEqual(overshoot.g, 1.0, accuracy: 0.001)
        XCTAssertEqual(overshoot.b, 1.0, accuracy: 0.001)
    }

    /// Fraction is clamped to [0, 1] (negative values).
    func test_rgb_mixed_clampsFractionBelowZero() {
        let red = RGB(r: 1, g: 0, b: 0)
        let undershoot = red.lightened(by: -0.5)
        // For fraction = -0.5: clamp to 0.0 → unchanged
        XCTAssertEqual(undershoot, red)
    }
}
