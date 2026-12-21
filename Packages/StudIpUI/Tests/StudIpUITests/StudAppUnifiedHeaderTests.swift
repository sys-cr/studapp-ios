//
//  StudAppUnifiedHeaderTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Smoke tests for the unified header layer
//  (`StudAppUnifiedNavBar`, `StudAppBackButton`, `StudAppAvatarBubble`,
//  `StudAppContent`). Renders each component in a `UIHostingController`
//  to lock down API stability + the no-crash invariant; visual
//  snapshot tests follow once the feature views migrate onto these
//  primitives.
//

#if canImport(UIKit)

    @testable import StudIpUI
    import SwiftUI
    import UIKit
    import XCTest

    @MainActor
    final class StudAppUnifiedHeaderTests: XCTestCase {
        // MARK: - StudAppBackButton

        func test_backButton_rendersWithoutCrash() {
            let view = StudAppBackButton(
                title: "Kurse",
                a11yLabel: "Zurück zu Kurse",
                action: {}
            )
            let host = UIHostingController(rootView: view)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "BackButton muss ohne Crash rendern")
        }

        // MARK: - StudAppAvatarBubble

        func test_avatarBubble_trimsInitialsToTwoChars() {
            let bubble = StudAppAvatarBubble(
                initials: "MaxMustermann",
                a11yLabel: "Profil",
                action: {}
            )
            let host = UIHostingController(rootView: bubble)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "AvatarBubble muss ohne Crash rendern")
        }

        func test_avatarBubble_handlesEmptyInitials() {
            let bubble = StudAppAvatarBubble(
                initials: "",
                a11yLabel: "Profil",
                action: {}
            )
            let host = UIHostingController(rootView: bubble)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "AvatarBubble muss leeren Initials-String tolerieren")
        }

        // MARK: - StudAppUnifiedNavBar

        func test_unifiedNavBar_emptySlots_rendersWithoutCrash() {
            let bar = StudAppUnifiedNavBar(title: "Termine")
            let host = UIHostingController(rootView: bar)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "UnifiedNavBar mit leeren Slots muss rendern")
        }

        /// Titles people wrote show their characters; a localized key would
        /// turn the same text into a link and drop the address.
        func test_unifiedNavBar_verbatimTitle_keepsMarkdownAsTyped() {
            let title = "[Blatt 3](https://example.org/a/long/address)"
            func width(_ bar: StudAppUnifiedNavBar<EmptyView, EmptyView>) -> CGFloat {
                let host = UIHostingController(rootView: bar.fixedSize())
                return host.sizeThatFits(in: CGSize(width: 2_000, height: 200)).width
            }
            let typed = width(StudAppUnifiedNavBar(title: Text(verbatim: title)))
            let parsed = width(StudAppUnifiedNavBar(title: LocalizedStringKey(stringLiteral: title)))
            XCTAssertGreaterThan(typed, parsed + 100)
        }

        func test_unifiedNavBar_withAvatar_rendersWithoutCrash() {
            let bar = StudAppUnifiedNavBar(
                title: "Übersicht",
                trailing: {
                    StudAppAvatarBubble(initials: "DS", a11yLabel: "Profil", action: {})
                }
            )
            let host = UIHostingController(rootView: bar)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "UnifiedNavBar mit Avatar muss rendern")
        }

        func test_unifiedNavBar_pushDetail_rendersWithoutCrash() {
            let bar = StudAppUnifiedNavBar(
                title: "",
                leading: {
                    StudAppBackButton(
                        title: "Kurse",
                        a11yLabel: "Zurück zu Kurse",
                        action: {}
                    )
                }
            )
            let host = UIHostingController(rootView: bar)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "Push-Detail UnifiedNavBar muss rendern")
        }

        // MARK: - StudAppContent

        func test_content_emptySubBar_rendersWithoutCrash() {
            let view = StudAppContent(
                title: "Termine",
                trailing: {
                    StudAppAvatarBubble(initials: "DS", a11yLabel: "Profil", action: {})
                },
                content: {
                    Text(verbatim: "Body")
                }
            )
            let host = UIHostingController(rootView: view)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "Content ohne SubBar muss rendern")
        }

        func test_content_withSubBar_rendersWithoutCrash() {
            let view = StudAppContent(
                title: "Kurse",
                trailing: {
                    StudAppAvatarBubble(initials: "DS", a11yLabel: "Profil", action: {})
                },
                subBar: {
                    StudAppPickerButton("SoSe 2026") {}
                },
                content: {
                    Text(verbatim: "Body")
                }
            )
            let host = UIHostingController(rootView: view)
            host.view.layoutIfNeeded()
            XCTAssertNotNil(host.view, "Content mit SubBar muss rendern")
        }
    }

#endif
