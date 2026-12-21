// DeltaSyncPropertyTests.swift
// StudIpCoreTests / Sync
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Seeded properties for the delta-vs-full decision and the wire stamp,
// with the clock landing exactly on the boundaries (equal timestamps) as
// often as between them.

@testable import StudIpCore
import XCTest

final class DeltaSyncPropertyTests: StudIpTestCase {
    /// The stamp on the wire may be earlier than the run start, never later:
    /// a later one would skip rows changed in the same second the run began.
    func test_property_wireStampNeverLiesAfterTheStamp() {
        self.forAll(cases: 200) { rng, label in
            let stamp = Date(timeIntervalSince1970: Double.random(in: 1_600_000_000 ... 1_900_000_000, using: &rng))
            let wire = DeltaSyncFilter.filters(forStamp: stamp)[DeltaSyncFilter.queryKey]
            let parsed = wire.flatMap { DeltaSyncFilter.iso8601.date(from: $0) }
            XCTAssertNotNil(parsed, label)
            if let parsed {
                XCTAssertLessThanOrEqual(parsed, stamp, "\(label): \(wire ?? "")")
                XCTAssertLessThan(stamp.timeIntervalSince(parsed), 1, label)
            }
        }
    }

    func test_property_deltaStampIsThePriorSuccessOrAFullFetch() {
        self.forAll(cases: 300) { rng, label in
            let lastFull = Date(timeIntervalSince1970: 1_800_000_000)
            let interval = FullSyncPolicy.fullFetchInterval
            // Boundaries on purpose: equal to lastSuccess, exactly one
            // interval after the full fetch, one tick either side.
            let lastSuccess = lastFull.addingTimeInterval(rng.pick([0, 1, 3_600, interval - 1, interval]))
            let now = rng.pick([
                lastSuccess, lastSuccess.addingTimeInterval(-1), lastSuccess.addingTimeInterval(1),
                lastFull.addingTimeInterval(interval), lastFull.addingTimeInterval(interval - 0.001),
                lastFull.addingTimeInterval(interval + 1)
            ])
            let force = rng.chance(0.2)
            let rejected = rng.chance(0.2)
            let prior = SyncOperation(
                orgId: "o",
                resource: .messages,
                lastSuccessAt: lastSuccess,
                lastAttemptAt: lastSuccess,
                filterUpdatedSince: lastSuccess,
                status: .idle,
                failureReason: nil,
                failureCount: 0,
                lastFullSyncAt: lastFull
            )

            let stamp = FullSyncPolicy.deltaStamp(prior: prior, now: now, deltaRejected: rejected, force: force)
            let fullDue = FullSyncPolicy.fullFetchDue(prior: prior, now: now)

            XCTAssertEqual(fullDue, now.timeIntervalSince(lastFull) >= interval, label)
            if let stamp {
                XCTAssertEqual(stamp, lastSuccess.addingTimeInterval(-FullSyncPolicy.deltaOverlap), label)
                XCTAssertLessThanOrEqual(stamp, now, "\(label): delta from the future")
                XCTAssertFalse(force || rejected || fullDue, label)
            } else {
                XCTAssertTrue(force || rejected || fullDue || now < lastSuccess, label)
            }
            // After a completed run the next delta starts where this run
            // started, so nothing changed during the run is skipped.
            let next = FullSyncPolicy.completedOperation(
                prior: prior,
                orgId: "o",
                resource: .messages,
                startedAt: now,
                wasFullFetch: stamp == nil
            )
            XCTAssertEqual(next.lastSuccessAt, now, label)
            XCTAssertEqual(next.lastFullSyncAt, stamp == nil ? now : lastFull, label)
        }
    }
}
