//
//  MensaDataProviding.swift
//  StudIpCore / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Provider abstraction for canteen menus.
//
//  `CachedMensaProvider` (StudIpPlatform) is the production implementation:
//  the public OpenMensa API behind an on-device cache. A later proxy client
//  against the backend (deferred) returns the same domain shape, so the UI
//  never sees the difference.
//

import Foundation

/// Fetches normalized canteen menus. Implementations must be safe to call
/// off the main actor (the UI never blocks a frame on a fetch).
public protocol MensaDataProviding: Sendable {
    /// The menus of one canteen on several days.
    ///
    /// - Parameters:
    ///   - canteenId: OpenMensa canteen id (from `Organization.mensaProvider`).
    ///   - days: The days to resolve.
    /// - Returns: One ``MensaDayMenu`` per requested date, keyed by the date
    ///   exactly as passed in – including the closed / no-plan empty states,
    ///   which are *not* errors. A date missing from the result could not be
    ///   resolved (error state for that day only).
    /// - Throws: ``MensaError`` when not a single requested day could be
    ///   resolved.
    func menus(canteenId: Int, on days: [Date]) async throws -> [Date: MensaDayMenu]

    /// Static metadata (name, city) of a canteen, for labelling the location
    /// carousel.
    ///
    /// - Throws: ``MensaError`` on transport or decode failures.
    func canteen(canteenId: Int) async throws -> Canteen
}

public extension MensaDataProviding {
    /// The menu of one canteen on one day.
    func dayMenu(canteenId: Int, on date: Date) async throws -> MensaDayMenu {
        guard let menu = try await self.menus(canteenId: canteenId, on: [date])[date] else {
            throw MensaError.malformedResponse
        }
        return menu
    }
}

/// Errors a ``MensaDataProviding`` may throw. Closed canteens and empty plans
/// are **not** errors – they are normal ``MensaDayMenu/State`` values.
public enum MensaError: Error, Equatable, Sendable {
    /// Network transport failed (offline, timeout, TLS …).
    case transport
    /// Server returned a non-success, non-404 status.
    case http(status: Int)
    /// Response body was not the expected JSON shape.
    case malformedResponse

    /// Whether an outdated cached copy may stand in for the answer.
    ///
    /// Yes when OpenMensa is unreachable, overloaded or answered garbage –
    /// the menu itself is unchanged as far as we know. No for any other 4xx:
    /// the server answered and said the request is wrong (unknown canteen,
    /// gone), so an old copy would present something that no longer exists.
    public var allowsStaleFallback: Bool {
        switch self {
        case .transport, .malformedResponse: true
        case let .http(status): status == 429 || (500 ..< 600).contains(status)
        }
    }
}
