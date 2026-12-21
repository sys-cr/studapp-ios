//
//  BackgroundTaskDeadline.swift
//  StudIpPlatform / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The two guarantees a background task needs from its body, kept apart
//  from `BGTaskScheduler` so they are testable on every platform:
//
//    - `BackgroundTaskDeadline.run` returns at the deadline even when the
//      work ignores cancellation, and cancels the work at that point.
//    - `BackgroundTaskCompletion` lets exactly one of the competing
//      completers (work finished, watchdog, system expiration) report.
//

import Foundation

/// Hard deadline around an async unit of work.
public enum BackgroundTaskDeadline {
    /// How a deadline-bounded run ended.
    public enum Outcome: Sendable, Equatable {
        /// The work returned in time with its own success flag.
        case finished(success: Bool)
        /// The deadline passed first; the work was cancelled.
        case timedOut

        /// What to report to the system.
        public var succeeded: Bool {
            if case let .finished(success) = self { return success }
            return false
        }
    }

    /// Runs `operation` and returns when it finishes or `timeout` passes,
    /// whichever comes first. On timeout the operation is cancelled but not
    /// awaited: a stuck request must not hold the task past its budget. The
    /// caller's own cancellation is forwarded to the operation.
    public static func run(
        timeout: TimeInterval,
        operation: @Sendable @escaping () async -> Bool
    ) async -> Outcome {
        let work = Task { await operation() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Outcome, Never>) in
                let first = FirstOutcome(continuation)
                let timer = Task {
                    try? await Task.sleep(nanoseconds: UInt64(max(timeout, 0) * 1_000_000_000))
                    guard Task.isCancelled == false else { return }
                    if first.resolve(.timedOut) { work.cancel() }
                }
                Task {
                    let success = await work.value
                    timer.cancel()
                    first.resolve(.finished(success: success))
                }
            }
        } onCancel: {
            work.cancel()
        }
    }

    /// Resumes its continuation once; later results are dropped.
    /// `@unchecked Sendable`: `continuation` is guarded by `lock`.
    private final class FirstOutcome: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Outcome, Never>?

        init(_ continuation: CheckedContinuation<Outcome, Never>) {
            self.continuation = continuation
        }

        @discardableResult
        func resolve(_ outcome: Outcome) -> Bool {
            self.lock.lock()
            let pending = self.continuation
            self.continuation = nil
            self.lock.unlock()
            pending?.resume(returning: outcome)
            return pending != nil
        }
    }
}

/// Reports a background task's completion exactly once. The work, the
/// deadline and the system's expiration handler race to finish the same
/// task; `BGTask.setTaskCompleted` must not be called a second time.
///
/// `@unchecked Sendable`: `report` is only read, `isCompleted` is guarded
/// by `lock`.
public final class BackgroundTaskCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var isCompleted = false
    private let report: (Bool) -> Void

    /// Wraps the closure that reports to the system.
    public init(_ report: @escaping (Bool) -> Void) {
        self.report = report
    }

    /// Reports `success` if nobody reported before. Returns whether this
    /// call was the one that reported.
    @discardableResult
    public func complete(success: Bool) -> Bool {
        self.lock.lock()
        let first = self.isCompleted == false
        self.isCompleted = true
        self.lock.unlock()
        if first { self.report(success) }
        return first
    }
}
