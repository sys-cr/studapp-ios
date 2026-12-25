// BlubberOutboxTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Outbox policy: serial per thread, exponential backoff, final vs.
// retryable failures, and the duplicate check that replaces the missing
// idempotency key.

@testable import StudIpCore
import XCTest

final class BlubberOutboxTests: StudIpTestCase {
    private typealias Policy = BlubberOutboxPolicy
    private typealias F = BlubberFixtures

    // MARK: - Backoff

    func test_delay_doublesPerAttemptAndCaps() {
        XCTAssertEqual(Policy.delay(forAttempt: 1), 2)
        XCTAssertEqual(Policy.delay(forAttempt: 2), 4)
        XCTAssertEqual(Policy.delay(forAttempt: 5), 32)
        XCTAssertEqual(Policy.delay(forAttempt: 20), Policy.maxDelay)
    }

    func test_delay_jitterStaysWithinTwentyPercent() {
        let base = Policy.delay(forAttempt: 3)
        XCTAssertEqual(Policy.delay(forAttempt: 3, jitter: 0.5), base)
        XCTAssertEqual(Policy.delay(forAttempt: 3, jitter: 0), base * 0.8, accuracy: 0.001)
        XCTAssertEqual(Policy.delay(forAttempt: 3, jitter: 1), base * 1.2, accuracy: 0.001)
    }

    // MARK: - Failure classification

    func test_isRetryable_offlineRateLimitAndServerErrors() {
        for status in [nil, 408, 429, 500, 502, 503] as [Int?] {
            XCTAssertTrue(Policy.isRetryable(status: status), "\(String(describing: status))")
        }
    }

    func test_isRetryable_falseForClientRejections() {
        for status in [400, 403, 404, 422] {
            XCTAssertFalse(Policy.isRetryable(status: status), "\(status)")
        }
    }

    func test_afterFailure_schedulesRetryWithBackoff() {
        let item = F.outboxItem(attempt: 0, state: .sending)
        let next = Policy.afterFailure(item, status: 503, now: F.now, jitter: 0.5)
        XCTAssertEqual(next.attempt, 1)
        XCTAssertEqual(next.state, .pending(nextAttemptAt: F.now.addingTimeInterval(2)))
    }

    func test_afterFailure_finalRejectionStaysOnTheMessage() {
        let item = F.outboxItem(attempt: 2, state: .sending)
        let next = Policy.afterFailure(item, status: 403, now: F.now, jitter: 0)
        XCTAssertEqual(next.state, .failed(status: 403))
        XCTAssertEqual(next.attempt, 2)
    }

    // MARK: - Scheduling

    func test_nextToSend_picksOldestDuePendingItem() {
        let due = F.outboxItem("a", createdAt: F.at(100), state: .pending(nextAttemptAt: F.at(10)))
        let later = F.outboxItem("b", createdAt: F.at(50), state: .pending(nextAttemptAt: F.at(5)))
        let future = F.outboxItem(
            "c",
            createdAt: F.at(200),
            state: .pending(nextAttemptAt: F.now.addingTimeInterval(60))
        )
        XCTAssertEqual(Policy.nextToSend([later, future, due], now: F.now)?.id, "a")
    }

    func test_nextToSend_isStrictlySerialPerThread() {
        let sending = F.outboxItem("a", state: .sending)
        let due = F.outboxItem("b", state: .pending(nextAttemptAt: F.at(10)))
        XCTAssertNil(Policy.nextToSend([sending, due], now: F.now))
    }

    func test_nextToSend_ignoresFailedAndSent() {
        let failed = F.outboxItem("a", state: .failed(status: 422))
        let sent = F.outboxItem("b", state: .sent(serverId: "srv"))
        XCTAssertNil(Policy.nextToSend([failed, sent], now: F.now))
    }

    // MARK: - Duplicate check before retry

    /// The check with device and server clock in step.
    private func duplicate(of item: BlubberOutboxItem, in comments: [BlubberComment]) -> BlubberComment? {
        Policy.duplicate(
            of: item, in: comments, notBefore: Policy.earliestCopy(of: item, now: F.now, clockOffset: 0)
        )
    }

    func test_earliestCopy_isServerTime() {
        let item = F.outboxItem(createdAt: F.at(300), state: .sending)
        XCTAssertEqual(
            Policy.earliestCopy(of: item, now: F.now, clockOffset: -600),
            F.at(900 + Policy.clockSkew)
        )
    }

    /// The device clock ran ahead when the message was queued and was
    /// corrected since.
    func test_earliestCopy_isNeverLaterThanNow() {
        let item = F.outboxItem(createdAt: F.now.addingTimeInterval(3_600), state: .sending)
        XCTAssertEqual(Policy.earliestCopy(of: item, now: F.now, clockOffset: 0), F.at(Policy.clockSkew))
    }

    func test_duplicate_findsOwnCommentWithSameContentAfterCreation() {
        let item = F.outboxItem(content: "Bis  morgen! ", createdAt: F.at(300), state: .sending)
        let match = F.comment("srv", mkdate: F.at(200), author: F.me, body: "Bis morgen!")
        let other = F.comment("x", mkdate: F.at(200), author: F.other, body: "Bis morgen!")
        XCTAssertEqual(self.duplicate(of: item, in: [other, match])?.id, "srv")
    }

    func test_duplicate_ignoresCommentsOlderThanTheAttempt() {
        let item = F.outboxItem(content: "Bis morgen!", createdAt: F.at(300), state: .sending)
        let stale = F.comment("srv", mkdate: F.at(400), author: F.me, body: "Bis morgen!")
        XCTAssertNil(self.duplicate(of: item, in: [stale]))
    }

    func test_duplicate_ignoresDifferentContent() {
        let item = F.outboxItem(content: "Bis morgen!", createdAt: F.at(300), state: .sending)
        let different = F.comment("srv", mkdate: F.at(200), author: F.me, body: "Bis übermorgen!")
        XCTAssertNil(self.duplicate(of: item, in: [different]))
    }

    func test_isRetryable_statusZeroMeansNoAnswer() {
        XCTAssertTrue(Policy.isRetryable(status: 0), "no HTTP answer at all – offline")
        XCTAssertFalse(Policy.isRetryable(status: 1), "any real status is judged by its value")
    }

    // MARK: - Interrupted delivery

    /// An item left in `.sending` comes back due, with a *higher* attempt
    /// counter: only a retry (attempt > 0) looks for the copy the server may
    /// already hold before posting again.
    func test_recoverInterrupted_raisesTheAttemptAndMakesItDue() {
        let stuck = F.outboxItem("a", attempt: 1, state: .sending)
        let waiting = F.outboxItem("b", attempt: 0, state: .pending(nextAttemptAt: F.at(10)))

        let recovered = Policy.recoverInterrupted([stuck, waiting], now: F.now)

        XCTAssertEqual(recovered.map(\.id), ["a"])
        XCTAssertEqual(recovered.first?.attempt, 2)
        XCTAssertEqual(recovered.first?.state, .pending(nextAttemptAt: F.now))
    }

    // MARK: - Scheduling order

    /// The oldest message goes first, whatever order the store returns.
    func test_nextToSend_prefersTheOldestCreatedItem() {
        let newer = F.outboxItem("new", createdAt: F.at(10), state: .pending(nextAttemptAt: F.at(5)))
        let older = F.outboxItem("old", createdAt: F.at(20), state: .pending(nextAttemptAt: F.at(5)))
        XCTAssertEqual(Policy.nextToSend([older, newer], now: F.now)?.id, "old")
        XCTAssertEqual(Policy.nextToSend([newer, older], now: F.now)?.id, "old")
    }

    /// Two messages written in the same instant keep the order the store
    /// lists them in – the order the timeline shows them – so the one shown
    /// first is also sent first.
    func test_nextToSend_sameCreationTime_keepsTheStoreOrder() {
        let first = F.outboxItem("first", createdAt: F.at(10), state: .pending(nextAttemptAt: F.at(5)))
        let second = F.outboxItem("second", createdAt: F.at(10), state: .pending(nextAttemptAt: F.at(5)))
        XCTAssertEqual(Policy.nextToSend([first, second], now: F.now)?.id, "first")
        XCTAssertEqual(Policy.nextToSend([second, first], now: F.now)?.id, "second")
    }

    /// Due exactly now counts as due.
    func test_nextToSend_itemDueExactlyNow_isSent() {
        let due = F.outboxItem("a", state: .pending(nextAttemptAt: F.now))
        XCTAssertEqual(Policy.nextToSend([due], now: F.now)?.id, "a")
    }

    // MARK: - Duplicate check boundaries

    /// The server clock may run behind: a comment stamped up to the skew
    /// before the send time still counts – exactly at the edge included.
    func test_duplicate_acceptsCommentExactlyAtTheClockSkewEdge() {
        let item = F.outboxItem(content: "Bis morgen!", createdAt: F.at(300), state: .sending)
        let edge = F.comment("srv", mkdate: F.at(300 + Policy.clockSkew), author: F.me, body: "Bis morgen!")
        let beyond = F.comment("old", mkdate: F.at(301 + Policy.clockSkew), author: F.me, body: "Bis morgen!")
        XCTAssertEqual(self.duplicate(of: item, in: [edge])?.id, "srv")
        XCTAssertNil(self.duplicate(of: item, in: [beyond]))
    }

    /// The first of two identical messages is not the copy of the second.
    func test_duplicate_skipsExcludedComments() {
        var item = F.outboxItem(content: "ok", createdAt: F.at(30), state: .sending)
        let first = F.comment("srv-1", mkdate: F.at(40), author: F.me, body: "ok")
        let second = F.comment("srv-2", mkdate: F.at(29), author: F.me, body: "ok")
        item.foreignCommentIds = ["srv-1"]
        XCTAssertNil(self.duplicate(of: item, in: [first]))
        XCTAssertEqual(self.duplicate(of: item, in: [first, second])?.id, "srv-2")
    }

    /// Either representation of the text may match: the raw markup the
    /// user typed or the plain text the server derived.
    func test_duplicate_matchesOnRawContentOrPlainTextAlone() {
        let item = F.outboxItem(content: "**Bis** morgen", createdAt: F.at(300), state: .sending)
        let base = F.comment("srv", mkdate: F.at(200), author: F.me, body: "x")
        let rawOnly = BlubberComment(
            id: "raw", orgId: base.orgId, threadId: base.threadId, authorId: F.me, authorName: nil,
            bodyHtml: "<b>Bis</b> morgen", bodyPlain: "Bis morgen", contentRaw: "**Bis** morgen",
            isWritable: true, mkdate: base.mkdate, chdate: base.chdate
        )
        let plainItem = F.outboxItem(content: "Bis morgen", createdAt: F.at(300), state: .sending)
        XCTAssertEqual(self.duplicate(of: item, in: [rawOnly])?.id, "raw")
        XCTAssertEqual(self.duplicate(of: plainItem, in: [rawOnly])?.id, "raw")
    }

    // MARK: - Persistence shape

    func test_item_codableRoundtrip() throws {
        let item = F.outboxItem(attempt: 3, state: .failed(status: 422))
        let data = try JSONEncoder().encode(item)
        XCTAssertEqual(try JSONDecoder().decode(BlubberOutboxItem.self, from: data), item)
    }
}
