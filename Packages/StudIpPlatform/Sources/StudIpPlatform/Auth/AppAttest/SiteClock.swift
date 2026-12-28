//
//  SiteClock.swift
//  StudIpPlatform / Auth / AppAttest
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import Foundation
import StudIpCore

/// The time at a site. A proof carries it, and the site refuses one that is
/// a few minutes off, so a wrong device clock must not end the session.
///
/// Measured once per site and launch and carried on with the system's
/// running clock, which nobody can set.
public final class SiteClock: @unchecked Sendable {
    /// Asks the server behind the URL for its time; `nil` without an answer.
    public typealias Fetch = @Sendable (URL) async -> Date?

    private struct Measurement {
        let time: Date
        let instant: ContinuousClock.Instant
    }

    private let fetch: Fetch
    private let deviceTime: @Sendable () -> Date
    private let lock = NSLock()
    private var measurements: [String: Measurement] = [:]

    /// - Parameters:
    ///   - deviceTime: the device clock, used while the site gives no time.
    ///   - fetch: the request for the server's time.
    public init(deviceTime: @escaping @Sendable () -> Date = { Date() }, fetch: @escaping Fetch) {
        self.deviceTime = deviceTime
        self.fetch = fetch
    }

    func now(at url: URL) async -> Date {
        let site = url.host ?? ""
        if let known = self.lock.withLock({ self.measurements[site] }) {
            return known.time.addingTimeInterval((ContinuousClock.now - known.instant) / .seconds(1))
        }
        guard let time = await self.fetch(url) else { return self.deviceTime() }
        self.lock.withLock { self.measurements[site] = Measurement(time: time, instant: .now) }
        return time
    }

    /// The `Date` header of the server's answer to a bodiless request. Any
    /// status will do, every answer carries it.
    public static func serverTime(at url: URL, using urlSession: URLSession, appVersion: String?) async -> Date? {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        request.announceAppVersion(appVersion)
        let answer = try? await urlSession.data(for: request).1
        return (answer as? HTTPURLResponse)?.value(forHTTPHeaderField: "Date").flatMap(JsonApiClient.parseHttpDate)
    }
}
