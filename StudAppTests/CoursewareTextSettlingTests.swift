//
//  CoursewareTextSettlingTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import XCTest

@MainActor
final class CoursewareTextSettlingTests: XCTestCase {
    func test_aPageWithoutTexts_settlesAfterTheGrace() async {
        let settling = CoursewareTextSettling()
        let task = Task { await settling.settle() }
        await Task.yield()
        XCTAssertFalse(settling.isSettled)

        try? await Task.sleep(for: CoursewareTextSettling.grace + .milliseconds(80))

        XCTAssertTrue(settling.isSettled)
        task.cancel()
    }

    func test_thePageWaitsForItsTexts() async {
        let settling = CoursewareTextSettling()
        let first = settling.begin()
        let second = settling.begin()
        let task = Task { await settling.settle() }

        try? await Task.sleep(for: CoursewareTextSettling.grace + .milliseconds(80))
        XCTAssertFalse(settling.isSettled, "two texts wait")
        settling.end(first)
        XCTAssertFalse(settling.isSettled, "one text waits")
        settling.end(second)

        XCTAssertTrue(settling.isSettled)
        task.cancel()
    }

    func test_aTextThatNeverLoads_holdsThePageNoLongerThanTheLimit() async {
        let settling = CoursewareTextSettling()
        _ = settling.begin()

        await settling.settle()

        XCTAssertTrue(settling.isSettled)
    }

    func test_aNewPageStartsCoveredAgain() async {
        let settling = CoursewareTextSettling()
        await settling.settle()
        XCTAssertTrue(settling.isSettled)

        let ticket = settling.begin()
        let task = Task { await settling.settle() }
        await Task.yield()
        XCTAssertFalse(settling.isSettled)
        try? await Task.sleep(for: CoursewareTextSettling.grace + .milliseconds(80))
        settling.end(ticket)

        XCTAssertTrue(settling.isSettled)
        task.cancel()
    }
}
