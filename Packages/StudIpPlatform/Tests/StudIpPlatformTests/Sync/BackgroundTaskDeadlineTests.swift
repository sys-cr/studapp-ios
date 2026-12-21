//
//  BackgroundTaskDeadlineTests.swift
//  StudIpPlatformTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The background refresh relies on two guarantees: the deadline returns in
//  time even when the sync ignores cancellation, and the task is completed
//  exactly once however the work, the watchdog and the system race.
//

@testable import StudIpPlatform
import XCTest

final class BackgroundTaskDeadlineTests: XCTestCase {
    // MARK: - Deadline

    func test_workFinishingInTime_reportsItsResult() async {
        let succeeded = await BackgroundTaskDeadline.run(timeout: 5) { true }
        let failed = await BackgroundTaskDeadline.run(timeout: 5) { false }

        XCTAssertEqual(succeeded, .finished(success: true))
        XCTAssertEqual(failed, .finished(success: false))
    }

    /// A request stuck in the network stack must not hold the task past its
    /// budget: the deadline answers without waiting for the work.
    func test_workIgnoringCancellation_timesOutAtDeadline() async {
        let stuck = Latch()
        let started = ContinuousClock.now

        let outcome = await BackgroundTaskDeadline.run(timeout: 0.1) {
            await stuck.wait()
            return true
        }

        XCTAssertEqual(outcome, .timedOut)
        XCTAssertFalse(outcome.succeeded)
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(2))
        await stuck.release()
    }

    func test_timeout_cancelsWork() async {
        let observed = Latch()

        _ = await BackgroundTaskDeadline.run(timeout: 0.05) {
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if Task.isCancelled { await observed.release() }
            return true
        }

        // Returns only once the work saw the cancellation.
        await observed.wait()
    }

    /// The system's expiration handler cancels the outer task; that has to
    /// reach the sync, which runs in an unstructured task of its own.
    func test_callerCancellation_reachesWork() async {
        let observed = Latch()
        let caller = Task {
            await BackgroundTaskDeadline.run(timeout: 30) {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if Task.isCancelled { await observed.release() }
                return Task.isCancelled == false
            }
        }

        caller.cancel()
        await observed.wait()
        let outcome = await caller.value
        XCTAssertEqual(outcome, .finished(success: false))
    }

    // MARK: - Completion

    func test_completion_reportsOnlyTheFirstCall() {
        let reports = Reports()
        let completion = BackgroundTaskCompletion { reports.append($0) }

        XCTAssertTrue(completion.complete(success: true))
        XCTAssertFalse(completion.complete(success: false))

        XCTAssertEqual(reports.values, [true])
    }

    func test_completion_racingCallers_reportOnce() {
        let reports = Reports()
        let completion = BackgroundTaskCompletion { reports.append($0) }

        DispatchQueue.concurrentPerform(iterations: 64) { index in
            completion.complete(success: index.isMultiple(of: 2))
        }

        XCTAssertEqual(reports.values.count, 1)
    }
}

// MARK: - Helpers

/// One-shot signal; `wait()` returns once `release()` was called.
private actor Latch {
    private var released = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if self.released { return }
        await withCheckedContinuation { self.waiters.append($0) }
    }

    func release() {
        self.released = true
        self.waiters.forEach { $0.resume() }
        self.waiters.removeAll()
    }
}

/// Thread-safe record of the reported completions.
private final class Reports: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Bool] = []

    var values: [Bool] {
        self.lock.withLock { self.storage }
    }

    func append(_ value: Bool) {
        self.lock.withLock { self.storage.append(value) }
    }
}
