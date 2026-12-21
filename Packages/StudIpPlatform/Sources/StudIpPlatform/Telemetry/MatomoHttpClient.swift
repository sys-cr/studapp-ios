//
//  MatomoHttpClient.swift
//  StudIpPlatform / Telemetry
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  HTTP implementation of ``MatomoClient`` against the Matomo tracking
//  API (`/matomo.php`).
//
//  Generic client: the tracker URL and site id are supplied by the
//  caller; no tracker URL is compiled into the app. The app currently
//  wires ``MatomoMockClient``; this client is not instantiated.
//
//  Implementation follows the Matomo tracking HTTP API:
//    https://developer.matomo.org/api-reference/tracking-api
//
//  Mandatory parameters: `idsite`, `rec=1`, `e_c` (category), `e_a`
//  (action). Optional: `e_n` (name), `dimension1`, `dimension2`.
//  Cookieless mode → we set **no** `_id` and no visitor cookie.
//

import Foundation
import OSLog
import StudIpCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// MatomoClient that sends cookieless events to the Matomo tracking HTTP API.
public actor MatomoHttpClient: MatomoClient {
    private let baseURL: URL
    private let siteId: String
    private let session: URLSession

    private var enabled: Bool
    private var dimensions: MatomoDimensions?

    private let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "telemetry.matomo.http"
    )

    /// - Parameters:
    ///   - baseURL: Full URL of the Matomo `matomo.php` endpoint
    ///     (e.g. `https://matomo.example.org/matomo.php`).
    ///   - siteId: Site ID of the iOS build (`"1"` by convention).
    ///   - session: Default `.shared`. Tests inject a mock.
    ///   - enabled: Initial opt-in state.
    public init(
        baseURL: URL,
        siteId: String,
        session: URLSession = .studAppHardened,
        enabled: Bool = false
    ) {
        self.baseURL = baseURL
        self.siteId = siteId
        self.session = session
        self.enabled = enabled
    }

    /// Turns tracking on or off.
    public func setEnabled(_ enabled: Bool) async {
        self.enabled = enabled
    }

    /// Sets the custom dimensions attached to subsequent events.
    public func setDimensions(_ dimensions: MatomoDimensions) async {
        self.dimensions = dimensions
    }

    /// Sends the event as a cookieless POST when tracking is enabled.
    public func track(_ event: MatomoEvent) async {
        guard self.enabled else { return }

        let wire = event.wire
        var components = URLComponents()
        var items: [URLQueryItem] = [
            URLQueryItem(name: "idsite", value: siteId),
            URLQueryItem(name: "rec", value: "1"),
            URLQueryItem(name: "apiv", value: "1"),
            URLQueryItem(name: "e_c", value: wire.category),
            URLQueryItem(name: "e_a", value: wire.action),
            // Cookieless: no `_id`, no visitor cookie. Anonymous
            // sessions, every request fresh.
            URLQueryItem(name: "send_image", value: "0")
        ]
        if let name = wire.name {
            items.append(URLQueryItem(name: "e_n", value: name))
        }
        if let dimensions {
            if let orgId = dimensions.orgId, orgId.isNotEmpty {
                items.append(URLQueryItem(name: "dimension1", value: orgId))
            }
            items.append(URLQueryItem(name: "dimension2", value: dimensions.appVersion))
        }
        components.queryItems = items
        let body = components.percentEncodedQuery ?? ""

        var request = URLRequest(url: baseURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(body.utf8)

        do {
            let (_, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse,
               (200 ..< 300).contains(http.statusCode) == false {
                self.logger.debug(
                    "Matomo HTTP \(http.statusCode, privacy: .public) for \(wire.category, privacy: .public)/\(wire.action, privacy: .public)"
                )
            }
        } catch {
            // Telemetry errors must NOT affect the app run.
            // Best effort: still log, swallow.
            self.logger.debug(
                "Matomo send failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }
}
