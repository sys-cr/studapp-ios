//
//  SnapshotMatrix.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import SnapshotTesting
@testable import StudApp
import StudIpUI
import SwiftUI
import XCTest

/// Share of pixels that must match. The references were recorded on iOS 27
/// (iPhone 16 Pro); on 27.2 all of them match exactly except the privacy
/// page, where the system draws one symbol about 400 pixels differently.
/// 0.02 % of a 1170 x 2532 render is 592 pixels, a square of 8 points: that
/// symbol passes, a missing icon or word does not. A change smaller than
/// that goes unnoticed, and other major versions need their own references.
private let snapshotPixelPrecision: Float = 0.9998

/// How close a pixel must be to count as a match (1 = identical colour).
/// 0.98 is below what the eye notices and above a colour swap.
private let snapshotPerceptualPrecision: Float = 0.98

/// The iOS versions the references fit: this major version, from this minor
/// version on. Update both together with the references.
private let snapshotReferenceVersion = (major: 27, minor: 2)

/// Whether the simulator runs an iOS version the references fit. iOS 26
/// places content below navigation bars differently, iOS 27.0 the sidebar
/// rows and bar buttons; the test then fails with this one reason instead of
/// image differences that look like a defect in the view.
@MainActor
func snapshotReferencesFitSystem(file: StaticString = #filePath, line: UInt = #line) -> Bool {
    let system = ProcessInfo.processInfo.operatingSystemVersion
    let (major, minor) = snapshotReferenceVersion
    guard system.majorVersion != major || system.minorVersion < minor else { return true }
    XCTFail(
        "The snapshot references need iOS \(major).\(minor) or a later iOS \(major), "
            + "not \(system.majorVersion).\(system.minorVersion)",
        file: file,
        line: line
    )
    return false
}

/// Captures a view in light and dark appearance, each at the default and at
/// the largest accessibility type size.
///
/// Four variants are the cheapest matrix that still catches the two failures
/// this harness exists for: a glyph that vanishes in one appearance because
/// it is drawn in a colour nobody checked, and a label that collides once the
/// type size grows. Both are invisible to a unit test and obvious in a render.
///
/// References live in `__Snapshots__` next to the test file and are stored via
/// Git LFS. A missing reference is written on the first run and reported as a
/// failure, which is the library's way of saying "nothing was compared yet".
@MainActor
func assertSnapshotMatrix(
    _ name: String,
    file: StaticString = #filePath,
    testName: String = #function,
    line: UInt = #line,
    @ViewBuilder _ content: () -> some View
) {
    guard snapshotReferencesFitSystem(file: file, line: line) else { return }
    // Two time zones, because not every formatter follows the default set
    // here: those that do render UTC, the others the zone of the test plan
    // (Europe/Berlin). Relative stamps are bucketed against a fixed instant,
    // so an image does not depend on the machine or the hour it ran.
    NSTimeZone.default = TimeZone(identifier: "UTC") ?? .gmt
    // The test host is the app, which applies the scheme stored on the
    // simulator; pin the default so a leftover choice cannot recolour
    // every reference.
    StudAppActiveColorScheme.apply(.aurora, increasedContrast: false)
    // Same for stored preferences (appearance, low-barrier mode, language):
    // views read them from an empty store instead of the simulator's.
    let preferences = UserDefaults(suiteName: "snapshot-tests") ?? .standard
    preferences.removePersistentDomain(forName: "snapshot-tests")
    let view = content()
        .environment(\.studAppPinnedNow, SnapshotFixtures.pinnedNow)
        .defaultAppStorage(preferences)
    let appearances: [(UIUserInterfaceStyle, String)] = [(.light, "light"), (.dark, "dark")]
    let sizes: [(UIContentSizeCategory, String)] = [
        (.large, "default"),
        (.accessibilityExtraExtraExtraLarge, "a11y")
    ]

    for (style, styleName) in appearances {
        for (size, sizeName) in sizes {
            let traits = UITraitCollection {
                $0.userInterfaceStyle = style
                $0.preferredContentSizeCategory = size
            }
            assertSnapshot(
                of: view,
                as: .image(
                    precision: snapshotPixelPrecision,
                    perceptualPrecision: snapshotPerceptualPrecision,
                    layout: .device(config: .iPhone13Pro),
                    traits: traits
                ),
                named: "\(name)_\(styleName)_\(sizeName)",
                file: file,
                testName: testName,
                line: line
            )
        }
    }
}
