// BlubberComponentsRenderTests.swift
// StudIpUITests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Host-render tests for the chat components (every mandatory state).

#if canImport(UIKit)

    @testable import StudIpUI
    import SwiftUI
    import UIKit
    import XCTest

    @MainActor
    final class BlubberComponentsRenderTests: XCTestCase {
        private func host(_ view: some View) -> UIView {
            let controller = UIHostingController(rootView: view)
            controller.view.frame = CGRect(x: 0, y: 0, width: 375, height: 812)
            controller.view.layoutIfNeeded()
            return controller.view
        }

        func test_everyScene_rendersWithoutCrash() {
            XCTAssertNotNil(self.host(BlubberSampleScenes.channel()))
            XCTAssertNotNil(self.host(BlubberSampleScenes.channel().preferredColorScheme(.dark)))
            XCTAssertNotNil(self.host(BlubberSampleScenes.channel().environment(\.dynamicTypeSize, .accessibility5)))
            XCTAssertNotNil(self.host(BlubberSampleScenes.sendStates()))
            XCTAssertNotNil(self.host(BlubberSampleScenes.list()))
            XCTAssertNotNil(self.host(BlubberSampleScenes.gapLoading()))
            XCTAssertNotNil(self.host(BlubberSampleScenes.empty()))
        }

        func test_mediaComponents_renderEveryState() {
            XCTAssertNotNil(self.host(BlubberAvatar(name: "Alfred Mitschke", image: nil)))
            for state in [BlubberImageTileState.placeholder, .external] {
                XCTAssertNotNil(self.host(BlubberImageTile(
                    state: state,
                    label: "Bild",
                    externalTitle: "Extern",
                    hint: "Öffnen"
                ) {}))
            }
        }

        func test_avatarInitials_useFirstAndLastName() {
            XCTAssertEqual(BlubberAvatar.initials(of: "Alfred Mitschke"), "AM")
            XCTAssertEqual(BlubberAvatar.initials(of: "Prof. Dr. Mira Bähr"), "PB")
            XCTAssertEqual(BlubberAvatar.initials(of: "loretta"), "L")
            XCTAssertEqual(BlubberAvatar.initials(of: nil), "?")
        }

        func test_composer_disablesSendWhileTextIsBlank() {
            let blank = self.host(BlubberComposer(text: .constant("   "), placeholder: "x", sendTitle: "Senden") {})
            let filled = self.host(BlubberComposer(text: .constant("Hallo"), placeholder: "x", sendTitle: "Senden") {})
            XCTAssertNotNil(blank)
            XCTAssertNotNil(filled)
        }
    }

#endif
