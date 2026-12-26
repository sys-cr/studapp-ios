//
//  FullSyncPolicyTests.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore
import XCTest

final class FullSyncPolicyTests: StudIpTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let hour: TimeInterval = 3_600

    private func operation(lastSuccessAgo: TimeInterval?, lastFullAgo: TimeInterval?) -> SyncOperation {
        SyncOperation(
            orgId: "org",
            resource: .events,
            lastSuccessAt: lastSuccessAgo.map { self.now.addingTimeInterval(-$0) },
            lastAttemptAt: self.now,
            lastFullSyncAt: lastFullAgo.map { self.now.addingTimeInterval(-$0) }
        )
    }

    /// Without any completed full fetch the next run has to page everything.
    func test_fullFetchDue_withoutPriorFullFetch() {
        XCTAssertTrue(FullSyncPolicy.fullFetchDue(prior: nil, now: self.now))
        XCTAssertTrue(FullSyncPolicy.fullFetchDue(
            prior: self.operation(lastSuccessAgo: self.hour, lastFullAgo: nil), now: self.now
        ))
        XCTAssertFalse(FullSyncPolicy.fullFetchDue(
            prior: self.operation(lastSuccessAgo: self.hour, lastFullAgo: self.hour), now: self.now
        ))
    }

    func test_noPriorRun_fetchesFully() {
        XCTAssertNil(FullSyncPolicy.deltaStamp(prior: nil, now: self.now))
    }

    func test_neverFullyFetched_fetchesFully() {
        let prior = self.operation(lastSuccessAgo: self.hour, lastFullAgo: nil)
        XCTAssertNil(FullSyncPolicy.deltaStamp(prior: prior, now: self.now))
    }

    func test_recentFullFetch_usesDeltaFromLastSuccess() {
        let prior = self.operation(lastSuccessAgo: self.hour, lastFullAgo: 23 * self.hour)
        XCTAssertEqual(
            FullSyncPolicy.deltaStamp(prior: prior, now: self.now),
            self.now.addingTimeInterval(-self.hour - FullSyncPolicy.deltaOverlap)
        )
    }

    /// The stamp is taken on the device, the comparison happens on the
    /// server: a device clock a few minutes ahead must not make the delta
    /// skip what changed on the server in those minutes.
    func test_deltaStamp_reachesBackBeforeTheLastSuccess() throws {
        let prior = self.operation(lastSuccessAgo: self.hour, lastFullAgo: 2 * self.hour)
        let lastSuccess = self.now.addingTimeInterval(-self.hour)
        let stamp = try XCTUnwrap(FullSyncPolicy.deltaStamp(prior: prior, now: self.now))
        XCTAssertLessThan(stamp, lastSuccess)
        XCTAssertGreaterThanOrEqual(lastSuccess.timeIntervalSince(stamp), 10 * 60)
        XCTAssertLessThanOrEqual(lastSuccess.timeIntervalSince(stamp), self.hour)
    }

    func test_fullFetchOlderThan24h_fetchesFully() {
        let prior = self.operation(lastSuccessAgo: self.hour, lastFullAgo: 24 * self.hour)
        XCTAssertNil(FullSyncPolicy.deltaStamp(prior: prior, now: self.now))
    }

    func test_clockWentBack_fetchesFully() {
        let prior = self.operation(lastSuccessAgo: -self.hour, lastFullAgo: self.hour)
        XCTAssertNil(FullSyncPolicy.deltaStamp(prior: prior, now: self.now))
    }

    func test_rejectedFilterOrForce_fetchesFully() {
        let prior = self.operation(lastSuccessAgo: self.hour, lastFullAgo: self.hour)
        XCTAssertNil(FullSyncPolicy.deltaStamp(prior: prior, now: self.now, deltaRejected: true))
        XCTAssertNil(FullSyncPolicy.deltaStamp(prior: prior, now: self.now, force: true))
    }

    func test_cooldown_endsWithTimeAndWhenTheClockGoesBack() {
        func isCoolingDown(_ lastSuccess: Date?) -> Bool {
            FullSyncPolicy.isCoolingDown(since: lastSuccess, now: self.now, seconds: 60)
        }
        XCTAssertFalse(isCoolingDown(nil))
        XCTAssertTrue(isCoolingDown(self.now))
        XCTAssertTrue(isCoolingDown(self.now.addingTimeInterval(-59)))
        XCTAssertFalse(isCoolingDown(self.now.addingTimeInterval(-60)))
        XCTAssertFalse(isCoolingDown(self.now.addingTimeInterval(2 * self.hour)))
    }

    func test_reconcileOnlyAfterCompleteFullFetch() {
        XCTAssertTrue(FullSyncPolicy.mayReconcile(wasFullFetch: true, anyBranchFailed: false))
        XCTAssertFalse(FullSyncPolicy.mayReconcile(wasFullFetch: true, anyBranchFailed: true))
        XCTAssertFalse(FullSyncPolicy.mayReconcile(wasFullFetch: false, anyBranchFailed: false))
    }

    func test_completedOperation_keepsLastFullOnDelta_andAdvancesOnFull() {
        let prior = self.operation(lastSuccessAgo: self.hour, lastFullAgo: 2 * self.hour)
        let delta = FullSyncPolicy.completedOperation(
            prior: prior, orgId: "org", resource: .events, startedAt: self.now, wasFullFetch: false
        )
        XCTAssertEqual(delta.lastSuccessAt, self.now)
        XCTAssertEqual(delta.lastFullSyncAt, prior.lastFullSyncAt)

        let full = FullSyncPolicy.completedOperation(
            prior: prior, orgId: "org", resource: .events, startedAt: self.now, wasFullFetch: true
        )
        XCTAssertEqual(full.lastFullSyncAt, self.now)
    }
}
