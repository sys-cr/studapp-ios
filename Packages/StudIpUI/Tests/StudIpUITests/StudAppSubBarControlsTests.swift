//
//  StudAppSubBarControlsTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Smoke tests for the unified SubBar vocabulary
//  (`StudAppSegmented`, `StudAppPickerButton`, `StudAppSearchField`,
//  `StudAppStepperButton`, `StudAppExpandRow`).
//
//  Same testing posture as `StudAppMainNavBarTests`: render each
//  component in a `UIHostingController` to lock down API stability +
//  the no-crash invariant. Visual snapshot tests follow once the
//  unification pass lands on the App target.
//

#if canImport(UIKit)

    @testable import StudIpUI
    import SwiftUI
    import UIKit
    import XCTest

    @MainActor
    final class StudAppSubBarControlsTests: XCTestCase {
        // MARK: - StudAppSegmented

        func test_segmented_rendersWithoutCrash() {
            let view = SegmentedHost()
            let host = UIHostingController(rootView: view)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "Segmented muss ohne Crash rendern")
        }

        // MARK: - StudAppPickerButton

        func test_pickerButton_rendersWithoutCrash() {
            var tapped = false
            let view = StudAppPickerButton("SoSe 2026") { tapped = true }
            let host = UIHostingController(rootView: view)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "PickerButton muss ohne Crash rendern")
            XCTAssertFalse(tapped, "Render allein darf den Tap nicht auslösen")
        }

        // MARK: - StudAppSearchField

        func test_searchField_rendersWithoutCrash() {
            let view = SearchFieldHost()
            let host = UIHostingController(rootView: view)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "SearchField muss ohne Crash rendern")
        }

        // MARK: - StudAppStepperButton

        func test_stepperButton_rendersWithoutCrash() {
            var backward = 0
            var forward = 0
            let view = StudAppStepperButton(
                label: "Di., 19. Mai",
                backwardA11yLabel: "Vorheriger Tag",
                forwardA11yLabel: "Nächster Tag",
                onBackward: { backward += 1 },
                onForward: { forward += 1 }
            )
            let host = UIHostingController(rootView: view)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "StepperButton muss ohne Crash rendern")
            XCTAssertEqual(backward, 0, "Render darf onBackward nicht auslösen")
            XCTAssertEqual(forward, 0, "Render darf onForward nicht auslösen")
        }

        // MARK: - StudAppExpandRow

        func test_expandRow_rendersWithoutCrash() {
            var tapped = 0
            let view = StudAppExpandRow("8 weitere anzeigen") { tapped += 1 }
            let host = UIHostingController(rootView: view)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "ExpandRow muss ohne Crash rendern")
            XCTAssertEqual(tapped, 0, "Render darf den Tap nicht auslösen")
        }
    }

    // MARK: - Test host views

    private struct SegmentedHost: View {
        @State private var mode: TestMode = .day

        var body: some View {
            StudAppSegmented(
                selection: self.$mode,
                options: [.day, .week],
                label: { mode in
                    switch mode {
                    case .day: "Tag"
                    case .week: "Woche"
                    }
                }
            )
        }
    }

    private struct SearchFieldHost: View {
        @State private var query: String = ""

        var body: some View {
            StudAppSearchField(
                text: self.$query,
                placeholder: "Suchen",
                clearA11yLabel: "Zurücksetzen"
            )
        }
    }

    private enum TestMode: Hashable { case day, week }

#endif
