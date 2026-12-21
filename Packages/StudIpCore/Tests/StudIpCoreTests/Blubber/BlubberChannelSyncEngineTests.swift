// BlubberChannelSyncEngineTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// The sync engine is an IO-free state machine: local state + server
// response in, request plan + persistence effects out. These tests pin
// the paging rules (tail via sort=-mkdate, strict since/before, one-second
// overlap, ID de-duplication, window refresh every fifth poll, retention).

@testable import StudIpCore
import XCTest

final class BlubberChannelSyncEngineTests: StudIpTestCase {
    private typealias Engine = BlubberChannelSyncEngine
    private typealias F = BlubberFixtures

    // MARK: - Planning

    func test_open_withEmptyState_fetchesTail() {
        var state = BlubberChannelSyncState()
        XCTAssertEqual(Engine.plan(.open, state: &state), .tail(limit: Engine.windowLimit))
    }

    func test_open_withHistory_fetchesTailAsWindowRefresh() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        XCTAssertEqual(Engine.plan(.open, state: &state), .tail(limit: Engine.windowLimit))
        XCTAssertEqual(state.pollCount, 0)
    }

    func test_poll_fetchesDeltaWithOneSecondOverlap() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        let request = Engine.plan(.poll, state: &state)
        XCTAssertEqual(request, .delta(since: F.at(61), limit: Engine.deltaLimit))
        XCTAssertEqual(state.pollCount, 1)
    }

    func test_everyFifthPoll_refreshesTheWindow() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        var requests: [BlubberSyncRequest?] = []
        for _ in 1 ... 5 {
            requests.append(Engine.plan(.poll, state: &state))
        }
        XCTAssertEqual(requests.compactMap { $0 }.filter { $0 == .tail(limit: Engine.windowLimit) }.count, 1)
        XCTAssertEqual(requests.last, .tail(limit: Engine.windowLimit))
    }

    func test_poll_withEmptyState_fetchesTail() {
        var state = BlubberChannelSyncState()
        XCTAssertEqual(Engine.plan(.poll, state: &state), .tail(limit: Engine.windowLimit))
    }

    func test_loadOlder_backfillsBeforeOldestKnown() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        XCTAssertEqual(
            Engine.plan(.loadOlder, state: &state),
            .backfill(before: F.at(3_600), limit: Engine.windowLimit)
        )
    }

    func test_fillGap_backfillsBeforeTheGapEnd() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        XCTAssertEqual(
            Engine.plan(.fillGap(before: F.at(7_200)), state: &state),
            .backfill(before: F.at(7_200), limit: Engine.windowLimit)
        )
    }

    func test_loadOlder_isNoopWhenHistoryExhausted() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        state.historyExhausted = true
        XCTAssertNil(Engine.plan(.loadOlder, state: &state))
    }

    func test_sinceInstallMode_pollsFromAnchorAndNeverBackfills() {
        var state = BlubberChannelSyncState()
        _ = Engine.apply(
            .tail(limit: Engine.windowLimit),
            response: BlubberSyncResponse(
                comments: [],
                requestedLimit: Engine.windowLimit,
                sortRejected: true,
                receivedAt: F.now
            ),
            known: [],
            state: &state
        )
        XCTAssertTrue(state.historyExhausted)
        XCTAssertEqual(Engine.plan(.poll, state: &state), .delta(since: F.at(1), limit: Engine.deltaLimit))
        XCTAssertNil(Engine.plan(.loadOlder, state: &state))
        XCTAssertEqual(Engine.plan(.open, state: &state), .delta(since: F.at(1), limit: Engine.deltaLimit))
    }

    // MARK: - Applying a tail

    func test_applyTail_fullPage_closesRangeAndLeavesHistoryOpen() throws {
        var state = BlubberChannelSyncState()
        let page = F.series(Engine.windowLimit)
        let effects = Engine.apply(
            .tail(limit: Engine.windowLimit),
            response: self.response(page),
            known: [],
            state: &state
        )
        XCTAssertEqual(effects, [.upsert(page.sortedByTimeline())])
        // The oldest second of a full page may hold more messages than fit;
        // it stays outside the complete window so `loadOlder` asks again.
        XCTAssertEqual(
            state.ranges.ranges,
            try [BlubberRange(
                from: XCTUnwrap(page.last?.mkdate).addingTimeInterval(1),
                to: XCTUnwrap(page.first?.mkdate)
            )]
        )
        XCTAssertFalse(state.historyExhausted)
    }

    func test_applyTail_shortPage_marksHistoryExhausted() {
        var state = BlubberChannelSyncState()
        let page = F.series(7)
        _ = Engine.apply(.tail(limit: Engine.windowLimit), response: self.response(page), known: [], state: &state)
        XCTAssertTrue(state.historyExhausted)
    }

    func test_applyTail_emptyChannel_deletesEverythingKnown() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        let known = F.series(3)
        let effects = Engine.apply(
            .tail(limit: Engine.windowLimit),
            response: self.response([]),
            known: known,
            state: &state
        )
        XCTAssertEqual(effects, [.delete(Set(known.map(\.id)))])
        XCTAssertTrue(state.historyExhausted)
    }

    func test_applyTail_asRefresh_deletesCommentsMissingInsideTheWindow() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        let known = F.series(5) // c5 … c1 (newest c5)
        let server = known.filter { $0.id != "c3" }
        let effects = Engine.apply(
            .tail(limit: Engine.windowLimit),
            response: self.response(server),
            known: known,
            state: &state
        )
        XCTAssertTrue(effects.contains(.delete(["c3"])))
        XCTAssertTrue(effects.contains(.upsert(server.sortedByTimeline())))
    }

    func test_applyTail_asRefresh_keepsKnownCommentsOlderThanTheWindow() {
        var state = self.stateWithRange(from: F.at(90_000), to: F.at(60))
        let old = F.comment("old", mkdate: F.at(80_000))
        let page = F.series(Engine.windowLimit)
        let effects = Engine.apply(
            .tail(limit: Engine.windowLimit),
            response: self.response(page),
            known: page + [old],
            state: &state
        )
        XCTAssertFalse(effects.contains { if case .delete = $0 { true } else { false } })
    }

    func test_applyTail_replacesEditedComments() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        let known = [F.comment("c1", mkdate: F.at(60), body: "alt")]
        let edited = [F.comment("c1", mkdate: F.at(60), chdate: F.at(10), body: "neu")]
        let effects = Engine.apply(
            .tail(limit: Engine.windowLimit),
            response: self.response(edited),
            known: known,
            state: &state
        )
        XCTAssertEqual(effects, [.upsert(edited)])
    }

    // MARK: - Applying a delta

    func test_applyDelta_extendsNewestRangeAndDedupsByID() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        let overlap = F.comment("c1", mkdate: F.at(60))
        let fresh = F.comment("c2", mkdate: F.at(5))
        let effects = Engine.apply(
            .delta(since: F.at(61), limit: Engine.deltaLimit),
            response: self.response([overlap, fresh]),
            known: [overlap],
            state: &state
        )
        XCTAssertEqual(effects, [.upsert([fresh])])
        XCTAssertEqual(state.ranges.newest, F.at(5))
        XCTAssertEqual(state.ranges.ranges.count, 1)
    }

    func test_applyDelta_empty_changesNothing() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        let before = state
        let effects = Engine.apply(
            .delta(since: F.at(61), limit: Engine.deltaLimit),
            response: self.response([]),
            known: [],
            state: &state
        )
        XCTAssertTrue(effects.isEmpty)
        XCTAssertEqual(state, before)
    }

    func test_applyDelta_fullPage_leavesRangeOpenForAnotherDelta() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(1_000))
        let page = F.series(Engine.deltaLimit, newestAgo: 10)
        _ = Engine.apply(
            .delta(since: F.at(1_001), limit: Engine.deltaLimit),
            response: self.response(page),
            known: [],
            state: &state
        )
        // Full page: the newest second may continue beyond the limit, so the
        // window stops one second short and the next delta covers it again.
        XCTAssertEqual(state.ranges.newest, F.at(11))
        XCTAssertEqual(Engine.plan(.poll, state: &state), .delta(since: F.at(12), limit: Engine.deltaLimit))
    }

    // MARK: - Applying a backfill

    func test_applyBackfill_mergesWithExistingRange() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        let older = F.series(Engine.windowLimit, newestAgo: 3_660, prefix: "o")
        let effects = Engine.apply(
            .backfill(before: F.at(3_600), limit: Engine.windowLimit),
            response: self.response(older),
            known: [],
            state: &state
        )
        XCTAssertEqual(effects, [.upsert(older.sortedByTimeline())])
        XCTAssertEqual(state.ranges.ranges.count, 1)
        // Full page: its oldest second is left open for the next backfill.
        XCTAssertEqual(state.ranges.oldest, older.last?.mkdate.addingTimeInterval(1))
        XCTAssertFalse(state.historyExhausted)
    }

    func test_applyBackfill_shortPage_marksHistoryExhausted() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        let older = F.series(3, newestAgo: 3_660, prefix: "o")
        _ = Engine.apply(
            .backfill(before: F.at(3_600), limit: Engine.windowLimit),
            response: self.response(older),
            known: [],
            state: &state
        )
        XCTAssertTrue(state.historyExhausted)
    }

    func test_applyBackfill_empty_marksHistoryExhaustedWithoutEffects() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        let effects = Engine.apply(
            .backfill(before: F.at(3_600), limit: Engine.windowLimit),
            response: self.response([]),
            known: [],
            state: &state
        )
        XCTAssertTrue(effects.isEmpty)
        XCTAssertTrue(state.historyExhausted)
    }

    // MARK: - Retention

    func test_retain_keepsNewestFiftyPlusEverythingUnread() {
        var state = self.stateWithRange(from: F.at(90_000), to: F.at(60))
        state.historyExhausted = true
        let comments = F.series(120) // c120 newest … c1 oldest, one per minute
        let visitedAt = comments[80].mkdate // c40 – everything newer than that is unread
        let toDelete = Engine.retain(comments, visitedAt: visitedAt, state: &state)
        XCTAssertEqual(toDelete.count, 120 - 80) // c1…c40 go
        XCTAssertFalse(toDelete.contains("c41"))
        XCTAssertTrue(toDelete.contains("c40"))
        XCTAssertEqual(state.ranges.oldest, comments[79].mkdate)
        XCTAssertFalse(state.historyExhausted)
    }

    func test_retain_keepsEverythingWhenBelowLimit() {
        var state = self.stateWithRange(from: F.at(3_600), to: F.at(60))
        state.historyExhausted = true
        let comments = F.series(20)
        XCTAssertTrue(Engine.retain(comments, visitedAt: nil, state: &state).isEmpty)
        XCTAssertTrue(state.historyExhausted)
    }

    // MARK: - Unread

    func test_unreadCount_countsOthersNewerThanVisitedAt() {
        let comments = [
            F.comment("mine", mkdate: F.at(10), author: F.me),
            F.comment("new", mkdate: F.at(20)),
            F.comment("boundary", mkdate: F.at(100)),
            F.comment("old", mkdate: F.at(200))
        ]
        XCTAssertEqual(Engine.unreadCount(in: comments, visitedAt: F.at(100), currentUserId: F.me), 1)
        XCTAssertEqual(Engine.unreadCount(in: comments, visitedAt: nil, currentUserId: F.me), 3)
    }

    func test_unreadCount_skipsHiddenAuthors() {
        let comments = [
            F.comment("hidden", mkdate: F.at(20), author: "user-hidden"),
            F.comment("visible", mkdate: F.at(10))
        ]
        let count = Engine.unreadCount(
            in: comments, visitedAt: nil, currentUserId: F.me, hiddenAuthorIds: ["user-hidden"]
        )
        XCTAssertEqual(count, 1)
    }

    // MARK: - Helpers

    private func stateWithRange(from: Date, to: Date) -> BlubberChannelSyncState {
        var state = BlubberChannelSyncState()
        state.ranges.insert(BlubberRange(from: from, to: to))
        return state
    }

    private func response(_ comments: [BlubberComment]) -> BlubberSyncResponse {
        BlubberSyncResponse(
            comments: comments,
            requestedLimit: comments.count >= Engine.windowLimit ? comments.count : Engine.windowLimit,
            receivedAt: F.now
        )
    }
}
