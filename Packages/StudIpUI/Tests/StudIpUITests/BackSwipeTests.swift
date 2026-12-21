//
//  BackSwipeTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Which drags count as "back". The start is measured from the page's own
//  left edge, so the same numbers hold beside an open sidebar.
//

@testable import StudIpUI
import XCTest

@MainActor
final class BackSwipeTests: XCTestCase {
    private func isBack(_ startX: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Bool {
        InteractivePopBackSwipeModifier.isBackSwipe(startX: startX, translation: CGSize(width: width, height: height))
    }

    func test_clearDragFromThePagesEdge_goesBack() {
        XCTAssertTrue(self.isBack(10, 160, 20))
        XCTAssertTrue(self.isBack(10, 160, -20))
    }

    func test_otherDrags_doNot() {
        XCTAssertFalse(self.isBack(40, 160, 0), "starts inside the page")
        XCTAssertFalse(self.isBack(10, 80, 0), "too short")
        XCTAssertFalse(self.isBack(10, 160, 150), "mostly vertical")
        XCTAssertFalse(self.isBack(10, -160, 0), "to the left")
    }
}
