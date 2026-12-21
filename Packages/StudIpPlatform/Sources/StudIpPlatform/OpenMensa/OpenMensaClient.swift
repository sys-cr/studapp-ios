//
//  OpenMensaClient.swift
//  StudIpPlatform / OpenMensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  URLSession transport for the public OpenMensa API v2.
//
//  Privacy: a bare JSON GET, no auth token, no PII, no tracking SDK. Mensa
//  data is public; the call carries nothing user-identifying. Decoding is
//  delegated to the pure ``OpenMensaDecoder`` in StudIpCore so the brittle
//  parsing stays unit-tested and transport-agnostic. Caching and the stale
//  fallback live one layer up, in ``CachedMensaProvider``.
//
//  Endpoints (base `https://openmensa.org/api/v2`):
//    GET /canteens/{id}/days?start=YYYY-MM-DD&limit=N → planned days + closed
//    GET /canteens/{id}/days/{YYYY-MM-DD}/meals       → dishes
//    GET /canteens/{id}                               → name, city
//  204 / 404 on the days list or the meals mean "no plan" – a graceful empty
//  state, never an error.
//

import Foundation
import OSLog
import StudIpCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The raw OpenMensa reads ``CachedMensaProvider`` builds on. A protocol so
/// the cache logic is testable without a network.
public protocol OpenMensaFetching: Sendable {
    /// Planned days of a canteen from `start` (`YYYY-MM-DD`) on, at most
    /// `limit` of them. A date absent from the list has no plan. Empty on
    /// 204 / 404.
    func days(canteenId: Int, start: String, limit: Int) async throws -> [OpenMensaDay]

    /// Dishes of one day (`YYYY-MM-DD`). `nil` on 204 / 404 (no plan).
    func meals(canteenId: Int, day: String) async throws -> [Meal]?

    /// Name and city of a canteen.
    func canteen(canteenId: Int) async throws -> Canteen
}

/// Fetches canteen data from the OpenMensa API v2.
public actor OpenMensaClient: OpenMensaFetching {
    private let baseURL: URL
    private let session: URLSession

    private let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "mensa.openmensa"
    )

    /// - Parameters:
    ///   - baseURL: API base, default the public OpenMensa v2 root.
    ///   - session: Default the hardened shared session (TLS 1.2 minimum, 1.3 preferred, no cookies).
    public init(
        baseURL: URL = .assert("https://openmensa.org/api/v2"),
        session: URLSession = .studAppHardened
    ) {
        self.baseURL = baseURL
        self.session = session
    }

    private func canteenURL(_ canteenId: Int) -> URL {
        self.baseURL
            .appendingPathComponent("canteens")
            .appendingPathComponent(String(canteenId))
    }

    public func days(canteenId: Int, start: String, limit: Int) async throws -> [OpenMensaDay] {
        let url = self.canteenURL(canteenId).appendingPathComponent("days")
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        // The list is paginated (`limit`/`page`, `X-Total-Pages`). Planned
        // days are distinct dates from `start` on, so `limit` = the number of
        // calendar days wanted always fits the range on the first page.
        components?.queryItems = [
            URLQueryItem(name: "start", value: start),
            URLQueryItem(name: "limit", value: String(max(1, limit)))
        ]
        guard let listURL = components?.url else { throw MensaError.malformedResponse }
        guard let data = try await self.get(listURL) else { return [] }
        return try OpenMensaDecoder.decodeDays(from: data)
    }

    public func meals(canteenId: Int, day: String) async throws -> [Meal]? {
        let url = self.canteenURL(canteenId)
            .appendingPathComponent("days")
            .appendingPathComponent(day)
            .appendingPathComponent("meals")
        guard let data = try await self.get(url) else { return nil }
        return try OpenMensaDecoder.decodeMeals(from: data)
    }

    public func canteen(canteenId: Int) async throws -> Canteen {
        // An unknown canteen is a 404 here, not an empty state.
        guard let data = try await self.get(self.canteenURL(canteenId)) else {
            throw MensaError.http(status: 404)
        }
        return try OpenMensaDecoder.decodeCanteen(from: data)
    }

    // MARK: - Transport

    /// Max 429 retries before giving up on a request.
    private static let maxRetries = 2
    /// Upper bound on any single backoff wait (seconds) so a hostile / large
    /// `Retry-After` can't stall the widget indefinitely.
    private static let maxBackoff: TimeInterval = 3

    /// Performs a GET. Returns `nil` on 204 / 404 (no data), the body on any
    /// other 2xx, and throws ``MensaError`` otherwise.
    ///
    /// OpenMensa rate-limits bursts (HTTP 429) – an institution with many
    /// canteens fans out enough requests to trip it. On 429 the call backs off
    /// (honouring `Retry-After`, capped) and retries a bounded number of times
    /// so a transient limit degrades to a short delay, not an empty card.
    private func get(_ url: URL) async throws -> Data? {
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpMethod = "GET"

        var attempt = 0
        while true {
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await self.session.data(for: request)
            } catch {
                self.logger.error("OpenMensa transport failure")
                throw MensaError.transport
            }

            guard let http = response as? HTTPURLResponse else {
                throw MensaError.malformedResponse
            }
            switch http.statusCode {
            case 204, 404:
                return nil
            case 200 ..< 300:
                return data
            case 429 where attempt < Self.maxRetries:
                let delay = Self.retryDelay(from: http, attempt: attempt)
                self.logger.notice(
                    "OpenMensa 429 – backing off \(delay, privacy: .public)s (attempt \(attempt + 1, privacy: .public))"
                )
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                attempt += 1
            default:
                self.logger.error("OpenMensa HTTP \(http.statusCode, privacy: .public)")
                throw MensaError.http(status: http.statusCode)
            }
        }
    }

    /// Backoff for a 429: the server's `Retry-After` (seconds) when present and
    /// sane, otherwise exponential (0.5s, 1s, …). Always capped at ``maxBackoff``.
    private static func retryDelay(from response: HTTPURLResponse, attempt: Int) -> TimeInterval {
        if let raw = response.value(forHTTPHeaderField: "Retry-After"),
           let seconds = TimeInterval(raw.trimmingCharacters(in: .whitespaces)), seconds > 0 {
            return min(seconds, self.maxBackoff)
        }
        return min(Self.maxBackoff, 0.5 * pow(2, Double(attempt)))
    }
}
