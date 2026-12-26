//
//  AppAttestOutageLog.swift
//  StudIpPlatform / Auth / AppAttest
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tells a short failure of App Attest from one that does not go away. Kept
//  in `UserDefaults`, because the tries are spread over many app starts. Per
//  site, so the sign-out removes it with the other per-tenant keys
//  (`DeviceTraces`).
//

import Foundation

/// Counts the failed proofs of each site since the last one that worked.
///
/// `@unchecked Sendable`: `UserDefaults` is thread-safe but not annotated. The
/// auth service runs one refresh per site at a time.
public final class AppAttestOutageLog: @unchecked Sendable {
    /// Prefix of the per-site key; the org id follows it.
    public static let keyPrefix = "auth.app_attest_outage.v1."

    /// An outage counts as lasting after this time …
    static let lastingAfter: TimeInterval = 24 * 3_600
    /// … and this many failures, so one early and one late do not suffice.
    static let lastingFailures = 4
    /// Failures closer together than this count once.
    static let countInterval: TimeInterval = 3_600

    private struct Outage: Codable {
        let since: Date
        var lastCounted: Date
        var failures: Int
    }

    private let defaults: UserDefaults

    /// Creates the log on the given defaults.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Notes a failure; `true` once the outage is a lasting one.
    func noteFailure(orgId: String, at now: Date) -> Bool {
        let outage = Self.adding(now, to: self.outage(orgId: orgId))
        self.defaults.set(try? JSONEncoder().encode(outage), forKey: Self.keyPrefix + orgId)
        return outage.failures >= Self.lastingFailures && now.timeIntervalSince(outage.since) >= Self.lastingAfter
    }

    /// Ends the outage: a proof worked, or the session it concerned is over.
    func clear(orgId: String) {
        self.defaults.removeObject(forKey: Self.keyPrefix + orgId)
    }

    /// A clock that was set back starts the count anew.
    private static func adding(_ now: Date, to outage: Outage?) -> Outage {
        guard var outage, now >= outage.lastCounted else {
            return Outage(since: now, lastCounted: now, failures: 1)
        }
        guard now.timeIntervalSince(outage.lastCounted) >= Self.countInterval else { return outage }
        outage.failures += 1
        outage.lastCounted = now
        return outage
    }

    private func outage(orgId: String) -> Outage? {
        self.defaults.data(forKey: Self.keyPrefix + orgId)
            .flatMap { try? JSONDecoder().decode(Outage.self, from: $0) }
    }
}
