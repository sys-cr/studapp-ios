// BlubberTimelineLoadTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Regression guard for the pure parts of a large channel: building the
// timeline rows and the retention pass over 20 000 comments. Generous
// bounds – this is not the device performance gate, it catches an
// accidental quadratic step.

@testable import StudIpCore
import XCTest

final class BlubberTimelineLoadTests: StudIpTestCase {
    private typealias F = BlubberFixtures

    private func largeChannel(_ count: Int) -> (comments: [BlubberComment], ranges: BlubberRangeSet) {
        var comments: [BlubberComment] = []
        comments.reserveCapacity(count)
        for index in 0 ..< count {
            comments.append(F.comment(
                "c\(index)",
                mkdate: F.at(Double(count - index) * 30),
                author: index % 7 == 0 ? F.me : F.other
            ))
        }
        var ranges = BlubberRangeSet()
        ranges.insert(BlubberRange(from: F.at(Double(count) * 30), to: F.at(Double(count / 2) * 30)))
        ranges.insert(BlubberRange(from: F.at(Double(count / 2 - 100) * 30), to: F.at(0)))
        return (comments.shuffled(), ranges)
    }

    func test_rowsFor20kComments_stayWellBelowOneSecond() {
        let channel = self.largeChannel(20_000)
        let start = Date()
        let rows = BlubberTimeline.rows(
            comments: channel.comments, ranges: channel.ranges, outbox: [], visitedAt: F.at(3_000), currentUserId: F.me
        )
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(rows.filter { if case .comment = $0 { true } else { false } }.count, 20_000)
        XCTAssertLessThan(elapsed, 1.0, "timeline build took \(elapsed) s")
        print("timeline rows for 20k comments: \(Int(elapsed * 1_000)) ms")
    }

    func test_retentionFor20kComments_stayWellBelowOneSecond() {
        let channel = self.largeChannel(20_000)
        var state = BlubberChannelSyncState()
        state.ranges = channel.ranges
        let start = Date()
        let dropped = BlubberChannelSyncEngine.retain(channel.comments, visitedAt: F.at(1_500), state: &state)
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(20_000 - dropped.count, 50, "keeps the newest 50 plus unread")
        XCTAssertLessThan(elapsed, 1.0, "retention took \(elapsed) s")
        print("retention over 20k comments: \(Int(elapsed * 1_000)) ms")
    }
}
