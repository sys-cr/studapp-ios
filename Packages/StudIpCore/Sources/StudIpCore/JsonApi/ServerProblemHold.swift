//
//  ServerProblemHold.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Decides whether a failed request reaches the person. The client reports
//  a problem right where a request fails, but only its caller knows whether
//  that was the end of it: a smaller page size may still succeed, a web link
//  opens without a ticket, a chat poll simply asks again. Such a caller runs
//  the request under a hold. What the hold caught is dropped unless the
//  caller releases it.
//

import Foundation

/// Holds back the problems of the requests run in ``during(isolation:_:)``.
///
/// `@unchecked Sendable`: the only mutable state is `last`, guarded by
/// `lock`.
public final class ServerProblemHold: @unchecked Sendable {
    /// The hold the current task runs under. Child and unstructured tasks
    /// inherit it, so it also covers a service's internal run tasks.
    @TaskLocal private static var current: ServerProblemHold?

    private let lock = NSLock()
    private var last: (@Sendable () async -> Void)?

    /// Creates an empty hold.
    public init() {}

    /// Runs `operation` and catches the problems its requests report.
    public func during<T>(
        isolation: isolated (any Actor)? = #isolation,
        _ operation: () async throws -> T
    ) async rethrows -> T {
        try await Self.$current.withValue(self) { try await operation() }
    }

    /// Reports the last problem caught: the request has failed for good.
    /// Under an outer hold the problem moves there.
    public func release() async {
        guard let report = self.takeLast() else { return }
        await Self.deliver(report)
    }

    /// Runs `operation` without ever reporting a problem: background work
    /// nobody sees, or a request whose failure has its own way out.
    public static func silently<T>(
        isolation: isolated (any Actor)? = #isolation,
        _ operation: () async throws -> T
    ) async rethrows -> T {
        try await ServerProblemHold().during { try await operation() }
    }

    /// Hands `report` to the hold of the current task, or runs it.
    static func deliver(_ report: @escaping @Sendable () async -> Void) async {
        if let current {
            current.keep(report)
        } else {
            await report()
        }
    }

    private func keep(_ report: @escaping @Sendable () async -> Void) {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.last = report
    }

    private func takeLast() -> (@Sendable () async -> Void)? {
        self.lock.lock()
        defer { self.lock.unlock() }
        defer { self.last = nil }
        return self.last
    }
}
