//
//  MailboxFullFetchTests.swift
//  StudIpCore / Tests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A full mailbox fetch pages over every message – nine hundred on a real
//  account, serially, because each page's link comes from the one before.
//  It runs weekly, and it asks for larger pages than the documented default.
//

@testable import StudIpCore
import XCTest

final class MailboxFullFetchTests: StudIpTestCase {
    private static let orgId = "dev"
    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    private static func operation(lastFullSyncAt: Date) -> SyncOperation {
        SyncOperation(
            orgId: self.orgId,
            resource: .messages,
            lastSuccessAt: lastFullSyncAt,
            lastAttemptAt: lastFullSyncAt,
            filterUpdatedSince: lastFullSyncAt,
            status: .idle,
            failureReason: nil,
            failureCount: 0,
            lastFullSyncAt: lastFullSyncAt
        )
    }

    func test_mailbox_skipsTheFullFetchOnTheSecondDay() {
        let twoDaysOld = Self.operation(lastFullSyncAt: Self.now.addingTimeInterval(-2 * 24 * 3_600))

        XCTAssertFalse(
            FullSyncPolicy.fullFetchDue(
                prior: twoDaysOld,
                now: Self.now,
                interval: FullSyncPolicy.mailboxFullFetchInterval
            ),
            "a two-day-old full fetch must not page the whole mailbox again"
        )
        XCTAssertTrue(
            FullSyncPolicy.fullFetchDue(prior: twoDaysOld, now: Self.now),
            "the cheap resources keep the daily rhythm"
        )
    }

    func test_mailbox_pagesEverythingAfterAWeek() {
        let eightDaysOld = Self.operation(lastFullSyncAt: Self.now.addingTimeInterval(-8 * 24 * 3_600))

        XCTAssertTrue(
            FullSyncPolicy.fullFetchDue(
                prior: eightDaysOld,
                now: Self.now,
                interval: FullSyncPolicy.mailboxFullFetchInterval
            ),
            "deletions on the server have to surface once a week"
        )
        XCTAssertNil(
            FullSyncPolicy.deltaStamp(
                prior: eightDaysOld,
                now: Self.now,
                interval: FullSyncPolicy.mailboxFullFetchInterval
            ),
            "a due full fetch carries no updated_since stamp"
        )
    }
}
