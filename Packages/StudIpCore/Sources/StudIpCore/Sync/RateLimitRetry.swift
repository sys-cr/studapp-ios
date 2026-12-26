//
// RateLimitRetry.swift
// StudIpCore / Sync
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Client-side backoff when a Stud.IP instance rate-limits the app. Lives in the
// sync layer on purpose: the JSON:API client reports the 429, the sync layer
// decides whether and when to try again.
//

import Foundation

/// Retries an operation the server answered with HTTP 429. Waits as long as
/// the server's `Retry-After` asks (capped at ``maxRetryAfter``), otherwise
/// backs off exponentially between attempts.
public struct RateLimitRetry: Sendable {
    /// Total attempts including the first one.
    public let maxAttempts: Int

    /// Delay before the second attempt; doubles for every further attempt.
    public let baseDelay: Duration

    /// Upper bound for a server-requested `Retry-After` wait.
    public static let maxRetryAfter: Duration = .seconds(60)

    private let sleep: @Sendable (Duration) async throws -> Void

    /// The policy the sync services use: three attempts, 2 s then 4 s apart.
    public static let standard = RateLimitRetry(sleep: { try await RateLimitRetry.standardSleep($0) })

    /// How ``standard`` waits. A task-local rather than a parameter because
    /// the policy is reached from deep inside every sync service; the fault
    /// matrix binds it around a run to record the requested waits instead of
    /// spending real minutes on a 429. Child and unstructured tasks inherit
    /// the binding, so it also covers the services' internal run tasks.
    @TaskLocal static var standardSleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    /// - Parameters:
    ///   - maxAttempts: How often a request is tried before it fails.
    ///   - baseDelay: Wait before the second attempt; it doubles from there.
    ///   - sleep: Injected so tests do not wait in real time.
    public init(
        maxAttempts: Int = 3,
        baseDelay: Duration = .seconds(2),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.maxAttempts = max(1, maxAttempts)
        self.baseDelay = baseDelay
        self.sleep = sleep
    }

    /// Runs `operation`, retrying only on HTTP 429 and only up to
    /// ``maxAttempts``. Every other error, and the last 429, is rethrown.
    public func run<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        var attempt = 1
        while true {
            do {
                return try await operation()
            } catch let error as JsonApiError where error.status == 429 && attempt < self.maxAttempts {
                try await self.sleep(self.delay(for: error, attempt: attempt))
                attempt += 1
            }
        }
    }

    /// Server-requested wait when present, exponential backoff otherwise.
    func delay(for error: JsonApiError, attempt: Int) -> Duration {
        guard let retryAfter = error.retryAfter else {
            return self.baseDelay * (1 << (attempt - 1))
        }
        // Clamp before converting: a huge server value would trap the
        // Int64 conversion and take the whole sync down with it.
        let cap = Double(Self.maxRetryAfter.components.seconds)
        return .milliseconds(Int64(min(max(retryAfter, 0), cap) * 1_000))
    }
}

public extension JsonApiClient {
    /// Collects every page of `path`. A rate-limited request restarts the
    /// collection after a backoff; callers must tolerate a repeated page
    /// (the sync services upsert idempotently, view models replace their list).
    /// `limit` stops the collection once that many items arrived; the page
    /// after that is never requested.
    ///
    /// Without a `limit` the result is always the whole collection: a
    /// cancelled task throws `CancellationError` and a chain of pages that
    /// ends too soon ``JsonApiError/incompletePaging``, so callers may replace
    /// or prune cached rows with it. With a `limit` both return what arrived
    /// so far, which may be nothing; such a result is for display only and
    /// must never be used to prune. `allowsPartial` does the same for the
    /// chain without a `limit`.
    func collectPages<R: JsonApiResource>(
        _ resource: R.Type,
        at path: String,
        filters: [String: String] = [:],
        includes: [String] = [],
        pageSize: Int = 30,
        limit: Int? = nil,
        allowsPartial: Bool = false,
        retry: RateLimitRetry = .standard
    ) async throws -> [R] {
        try await retry.run {
            var items: [R] = []
            guard let limit else {
                let pages = self.paginate(resource, at: path, filters: filters, includes: includes, pageSize: pageSize)
                do {
                    for try await item in pages {
                        items.append(item)
                    }
                } catch JsonApiError.incompletePaging where allowsPartial {
                    // What arrived is shown.
                }
                // A cancelled consumer sees the stream end without an error,
                // so the items may stop in the middle of the collection.
                try Task.checkCancellation()
                return items
            }
            do {
                // `paginate` runs ahead of its consumer and may already have
                // sent the next request when the limit is reached.
                try await self.walkPages(
                    resource, at: path, filters: filters, includes: includes, pageSize: pageSize
                ) { page, _ in
                    items.append(contentsOf: page.prefix(max(limit - items.count, 0)))
                    return items.count < limit
                }
            } catch is CancellationError where Task.isCancelled {
                // The searches cancel a running query on every keystroke and
                // drop its result; an error would surface as a failed search.
            } catch JsonApiError.incompletePaging {
                // What arrived is shown.
            }
            return items
        }
    }
}
