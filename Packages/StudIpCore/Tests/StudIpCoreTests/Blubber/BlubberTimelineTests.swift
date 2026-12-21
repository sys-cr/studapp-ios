// BlubberTimelineTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Row composition of a channel view: gaps, unread divider, outbox tail.

@testable import StudIpCore
import XCTest

final class BlubberTimelineTests: StudIpTestCase {
    private typealias F = BlubberFixtures

    func test_rows_placeUnreadDividerBeforeFirstUnseenForeignComment() {
        let comments = [
            F.comment("a", mkdate: F.at(300)),
            F.comment("mine", mkdate: F.at(200), author: F.me),
            F.comment("b", mkdate: F.at(100)),
            F.comment("c", mkdate: F.at(50))
        ]
        let rows = BlubberTimeline.rows(
            comments: comments,
            ranges: BlubberRangeSet(),
            outbox: [],
            visitedAt: F.at(250),
            currentUserId: F.me
        )
        XCTAssertEqual(rows.map(\.id), ["c-a", "c-mine", "unread", "c-b", "c-c"])
        XCTAssertEqual(rows[2], .unreadDivider(count: 2))
    }

    func test_rows_noDividerWhenNothingIsUnread() {
        let rows = BlubberTimeline.rows(
            comments: F.series(3),
            ranges: BlubberRangeSet(),
            outbox: [],
            visitedAt: F.now,
            currentUserId: F.me
        )
        XCTAssertFalse(rows.contains { if case .unreadDivider = $0 { true } else { false } })
    }

    func test_rows_insertGapBetweenKnownWindows() {
        var ranges = BlubberRangeSet()
        ranges.insert(BlubberRange(from: F.at(1_000), to: F.at(800)))
        ranges.insert(BlubberRange(from: F.at(300), to: F.at(0)))
        let comments = [F.comment("old", mkdate: F.at(900)), F.comment("new", mkdate: F.at(100))]
        let rows = BlubberTimeline.rows(
            comments: comments,
            ranges: ranges,
            outbox: [],
            visitedAt: F.at(850),
            currentUserId: F.me
        )
        XCTAssertEqual(rows.map(\.id), ["c-old", "gap-\(F.at(800).timeIntervalSince1970)", "unread", "c-new"])
        if case let .gap(range) = rows[1] {
            XCTAssertEqual(range, BlubberRange(from: F.at(800), to: F.at(300)))
        } else {
            XCTFail("expected a gap row")
        }
    }

    func test_rows_appendPendingOutboxOldestFirst_andDropSent() {
        let later = F.outboxItem("b", createdAt: F.at(10), state: .failed(status: 422))
        let earlier = F.outboxItem("a", createdAt: F.at(20), state: .sending)
        let sent = F.outboxItem("s", createdAt: F.at(5), state: .sent(serverId: "x"))
        let rows = BlubberTimeline.rows(
            comments: F.series(1),
            ranges: BlubberRangeSet(),
            outbox: [later, sent, earlier],
            visitedAt: F.now,
            currentUserId: F.me
        )
        XCTAssertEqual(rows.map(\.id), ["c-c1", "o-a", "o-b"])
    }
}
