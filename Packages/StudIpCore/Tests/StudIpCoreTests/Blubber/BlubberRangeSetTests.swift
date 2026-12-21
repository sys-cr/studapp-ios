// BlubberRangeSetTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// The local history of a channel is a set of closed time windows. Gaps
// between windows are what the UI shows as "load older messages".

@testable import StudIpCore
import XCTest

final class BlubberRangeSetTests: StudIpTestCase {
    private func date(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: seconds)
    }

    func test_range_normalisesReversedBounds() {
        let range = BlubberRange(from: date(200), to: date(100))
        XCTAssertEqual(range.from, self.date(100))
        XCTAssertEqual(range.to, self.date(200))
        XCTAssertTrue(range.contains(self.date(150)))
        XCTAssertFalse(range.contains(self.date(201)))
    }

    func test_insert_keepsDisjointRangesSortedOldestFirst() {
        var set = BlubberRangeSet()
        set.insert(BlubberRange(from: self.date(500), to: self.date(600)))
        set.insert(BlubberRange(from: self.date(100), to: self.date(200)))
        XCTAssertEqual(set.ranges.map(\.from), [self.date(100), self.date(500)])
        XCTAssertEqual(set.oldest, self.date(100))
        XCTAssertEqual(set.newest, self.date(600))
    }

    func test_insert_mergesOverlappingRanges() {
        var set = BlubberRangeSet()
        set.insert(BlubberRange(from: self.date(100), to: self.date(300)))
        set.insert(BlubberRange(from: self.date(250), to: self.date(400)))
        XCTAssertEqual(set.ranges, [BlubberRange(from: self.date(100), to: self.date(400))])
    }

    func test_insert_mergesRangesWithinOneSecondTolerance() {
        // A strict `filter[before]` window ends exactly one second short of
        // the next window; that must not read as a gap.
        var set = BlubberRangeSet()
        set.insert(BlubberRange(from: self.date(100), to: self.date(199)))
        set.insert(BlubberRange(from: self.date(200), to: self.date(300)))
        XCTAssertEqual(set.ranges.count, 1)
        XCTAssertEqual(set.ranges.first, BlubberRange(from: self.date(100), to: self.date(300)))
    }

    func test_insert_bridgesSeveralRangesAtOnce() {
        var set = BlubberRangeSet()
        set.insert(BlubberRange(from: self.date(100), to: self.date(200)))
        set.insert(BlubberRange(from: self.date(400), to: self.date(500)))
        set.insert(BlubberRange(from: self.date(700), to: self.date(800)))
        set.insert(BlubberRange(from: self.date(150), to: self.date(750)))
        XCTAssertEqual(set.ranges, [BlubberRange(from: self.date(100), to: self.date(800))])
    }

    func test_gaps_areTheOpenIntervalsBetweenRanges() {
        var set = BlubberRangeSet()
        set.insert(BlubberRange(from: self.date(100), to: self.date(200)))
        set.insert(BlubberRange(from: self.date(400), to: self.date(500)))
        set.insert(BlubberRange(from: self.date(700), to: self.date(800)))
        XCTAssertEqual(set.gaps(), [
            BlubberRange(from: self.date(200), to: self.date(400)),
            BlubberRange(from: self.date(500), to: self.date(700))
        ])
    }

    func test_gaps_emptyForZeroOrOneRange() {
        var set = BlubberRangeSet()
        XCTAssertTrue(set.gaps().isEmpty)
        set.insert(BlubberRange(from: self.date(1), to: self.date(2)))
        XCTAssertTrue(set.gaps().isEmpty)
    }

    func test_covers_isInclusiveAtBounds() {
        var set = BlubberRangeSet()
        set.insert(BlubberRange(from: self.date(100), to: self.date(200)))
        XCTAssertTrue(set.covers(self.date(100)))
        XCTAssertTrue(set.covers(self.date(200)))
        XCTAssertFalse(set.covers(self.date(99)))
        XCTAssertFalse(set.covers(self.date(201)))
    }

    func test_codableRoundtrip_preservesRanges() throws {
        var set = BlubberRangeSet()
        set.insert(BlubberRange(from: self.date(100), to: self.date(200)))
        set.insert(BlubberRange(from: self.date(400), to: self.date(500)))
        let data = try JSONEncoder().encode(set)
        let decoded = try JSONDecoder().decode(BlubberRangeSet.self, from: data)
        XCTAssertEqual(decoded, set)
    }
}
