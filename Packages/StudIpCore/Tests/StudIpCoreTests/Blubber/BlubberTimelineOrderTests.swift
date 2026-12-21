// BlubberTimelineOrderTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Stud.IP only sorts comments by `mkdate`; two comments can share the
// same second. The client orders by (mkdate, id) so a reload never
// reshuffles the list.

@testable import StudIpCore
import XCTest

final class BlubberTimelineOrderTests: StudIpTestCase {
    func test_sortedByTimeline_ordersByMkdateAscending() {
        let older = BlubberFixtures.comment("a", mkdate: BlubberFixtures.at(300))
        let newer = BlubberFixtures.comment("b", mkdate: BlubberFixtures.at(100))
        XCTAssertEqual([newer, older].sortedByTimeline().map(\.id), ["a", "b"])
    }

    func test_sortedByTimeline_breaksTiesById() {
        let stamp = BlubberFixtures.at(100)
        let comments = [
            BlubberFixtures.comment("zeta", mkdate: stamp),
            BlubberFixtures.comment("alpha", mkdate: stamp),
            BlubberFixtures.comment("mid", mkdate: stamp)
        ]
        XCTAssertEqual(comments.sortedByTimeline().map(\.id), ["alpha", "mid", "zeta"])
        XCTAssertEqual(comments.reversed().sortedByTimeline().map(\.id), ["alpha", "mid", "zeta"])
    }

    func test_sortedByTimeline_isIdempotent() {
        let comments = BlubberFixtures.series(20)
        let once = comments.sortedByTimeline()
        XCTAssertEqual(once.sortedByTimeline(), once)
    }
}
