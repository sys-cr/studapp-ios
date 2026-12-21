//
//  StudAppMainNavBarTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Smoke tests for the custom nav bar
//  (`studAppMainNavBar`) and the global UIKit appearance setup
//  (`StudAppGlobalAppearance`).
//
//  They lock down API stability
//  and the behavior of the appearance proxies (light/dark are picked
//  at render time by the system, so no color assertions at the RGB
//  level).
//

#if canImport(UIKit)

    @testable import StudIpUI
    import SwiftUI
    import UIKit
    import XCTest

    @MainActor
    final class StudAppMainNavBarTests: XCTestCase {
        // MARK: - StudAppMainNavBarModifier

        /// The modifier can render without an environment config – falls
        /// back to the empty `StudAppNavBar` with title (used for previews).
        func test_navBarModifier_rendersWithoutConfig() {
            let view = Color.clear.studAppMainNavBar(title: "tab.schedule.title")
            let host = UIHostingController(rootView: view)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "Rendering without a config must not crash")
        }

        /// The modifier renders with a toolbar config from the environment.
        func test_navBarModifier_rendersWithConfig() {
            let config = StudAppMainToolbarConfig(
                leading: { AnyView(EmptyView()) },
                trailingMenu: { AnyView(EmptyView()) }
            )
            let view = Color.clear
                .studAppMainNavBar(title: "tab.courses.title")
                .environment(\.studAppMainToolbar, config)

            let host = UIHostingController(rootView: view)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view)
        }

        /// `StudAppMainToolbarConfig` clamps avatar initials to 2 characters
        /// – guards against layout breakage with long strings (3+ chars
        /// would overflow the 28-pt avatar). Verified via the
        /// `TrailingSlot` construction the modifier uses internally.
        func test_trailingSlot_truncatesInitialsToTwoChars() {
            let slot = StudAppNavBar.TrailingSlot(
                initials: "ABCDE",
                a11yLabel: "Profil",
                perform: {}
            )
            XCTAssertEqual(slot.initials.count, 2)
            XCTAssertEqual(slot.initials, "AB")
        }

        /// Empty initials map to `?` so the avatar never looks
        /// empty (status is never communicated via color alone).
        func test_trailingSlot_emptyInitialsFallsBackToQuestionMark() {
            let slot = StudAppNavBar.TrailingSlot(
                initials: "",
                a11yLabel: "Profil",
                perform: {}
            )
            XCTAssertEqual(slot.initials, "?")
        }

        // MARK: - StudAppGlobalAppearance

        /// `apply` is idempotent – multiple calls keep the `appearance`
        /// proxies in a consistent state.
        func test_globalAppearance_applyIsIdempotent() {
            StudAppGlobalAppearance.apply()
            let firstNavBg = UINavigationBar.appearance().standardAppearance.backgroundColor

            StudAppGlobalAppearance.apply()
            let secondNavBg = UINavigationBar.appearance().standardAppearance.backgroundColor

            XCTAssertEqual(firstNavBg, secondNavBg)
        }

        /// NavigationBar appearance sets both `standardAppearance` and
        /// `scrollEdgeAppearance` – otherwise the bar changes color on
        /// scroll (the default since iOS 15).
        func test_globalAppearance_navBarHasMatchingScrollEdgeAppearance() {
            StudAppGlobalAppearance.apply()
            let standard = UINavigationBar.appearance().standardAppearance
            let scrollEdge = UINavigationBar.appearance().scrollEdgeAppearance
            XCTAssertNotNil(scrollEdge)
            XCTAssertEqual(standard.backgroundColor, scrollEdge?.backgroundColor)
        }

        /// NavigationBar tint is set – otherwise back button + bar buttons
        /// appear in system blue instead of brand indigo.
        func test_globalAppearance_navBarTintIsBranded() {
            StudAppGlobalAppearance.apply()
            XCTAssertNotNil(UINavigationBar.appearance().tintColor)
        }
    }

#endif
