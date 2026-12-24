//
//  OpenMensaDecoder.swift
//  StudIpCore / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Pure decoder for the OpenMensa API v2 wire format.
//
//  Kept platform-neutral and side-effect-free so the brittle parsing logic
//  is unit-testable against real captured payloads and shared by any
//  transport (URLSession today, a proxy later). No networking here.
//
//  Endpoints decoded:
//    GET /canteens/{id}/days?start=YYYY-MM-DD    → [ { date, closed:Bool }, … ]
//    GET /canteens/{id}/days/{YYYY-MM-DD}/meals  → [ meal, … ]
//    GET /canteens/{id}                          → { id, name, city }
//

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Decodes OpenMensa v2 JSON into the domain types. Static, stateless.
public enum OpenMensaDecoder {
    // MARK: - Days (planned days, open / closed)

    /// Decodes a `…/days?start=` response: the days the canteen has a plan
    /// for, each with its `closed` flag. A date absent from the list has no
    /// plan – the caller decides that, the decoder only reports what is there.
    ///
    /// Entries whose date is not a `YYYY-MM-DD` string are dropped; a
    /// duplicate date keeps its first occurrence.
    ///
    /// - Throws: ``MensaError/malformedResponse`` if the top level is not a
    ///   JSON array of `{ date, closed }` objects.
    public static func decodeDays(from data: Data) throws -> [OpenMensaDay] {
        guard let wire = try? JSONDecoder().decode([DayWire].self, from: data) else {
            throw MensaError.malformedResponse
        }
        var seen = Set<String>()
        return wire.compactMap { entry in
            guard self.isDayKey(entry.date), seen.insert(entry.date).inserted else { return nil }
            return OpenMensaDay(date: entry.date, closed: entry.closed)
        }
    }

    /// `true` for a `YYYY-MM-DD` string of digits.
    static func isDayKey(_ raw: String) -> Bool {
        let parts = raw.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2 else { return false }
        return parts.allSatisfy { $0.allSatisfy(\.isASCIIDigit) }
    }

    // MARK: - Meals

    /// Decodes a `…/days/{date}/meals` response into domain ``Meal`` values.
    ///
    /// Tolerates the feed's quirks: prices is an open map whose values may be
    /// `null` or absent (such entries are dropped, not errored), and prices
    /// may be supplied as integers or decimals. Duplicate meal IDs – some
    /// canteens list the same dish once per serving counter – are collapsed to
    /// the first occurrence so the day card shows each dish only once and the
    /// list keeps stable (unique) identity.
    ///
    /// - Throws: ``MensaError/malformedResponse`` if the top level is not a
    ///   JSON array of meal objects.
    public static func decodeMeals(from data: Data) throws -> [Meal] {
        guard let wire = try? JSONDecoder().decode([MealWire].self, from: data) else {
            throw MensaError.malformedResponse
        }
        var seen = Set<Int>()
        var meals: [Meal] = []
        meals.reserveCapacity(wire.count)
        for entry in wire where seen.insert(entry.id).inserted {
            meals.append(entry.toDomain())
        }
        return meals
    }

    // MARK: - Canteen metadata

    /// Decodes a `/canteens/{id}` response into a ``Canteen``.
    ///
    /// - Throws: ``MensaError/malformedResponse`` if the body is not the
    ///   expected `{ id, name, city? }` object.
    public static func decodeCanteen(from data: Data) throws -> Canteen {
        guard let wire = try? JSONDecoder().decode(CanteenWire.self, from: data) else {
            throw MensaError.malformedResponse
        }
        let city = wire.city?.isEmpty == true ? nil : wire.city
        return Canteen(id: wire.id, name: wire.name, city: city)
    }

    // MARK: - Date formatting

    /// Formats a day as OpenMensa expects it in the path: `YYYY-MM-DD`,
    /// in the time zone of the given calendar (default: current). The year is
    /// always Gregorian, whatever calendar the device is set to.
    public static func dayPathComponent(for date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let c = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: - Wire types

    private struct DayWire: Decodable {
        let date: String
        let closed: Bool
    }

    private struct CanteenWire: Decodable {
        let id: Int
        let name: String
        let city: String?
    }

    private struct MealWire: Decodable {
        let id: Int
        let name: String
        let category: String?
        let notes: [String]?
        /// Values may be null → optional. Missing key → empty map.
        let prices: [String: Double?]?

        func toDomain() -> Meal {
            let cleanedPrices = (self.prices ?? [:]).compactMapValues { $0 }
            return Meal(
                id: self.id,
                name: self.name,
                category: self.category ?? "",
                notes: self.notes ?? [],
                prices: cleanedPrices
            )
        }
    }
}

/// One planned day of a canteen, from the days list.
public struct OpenMensaDay: Hashable, Sendable {
    /// The day as `YYYY-MM-DD`.
    public let date: String
    /// `true` when the canteen is closed that day.
    public let closed: Bool

    /// Creates a planned day.
    public init(date: String, closed: Bool) {
        self.date = date
        self.closed = closed
    }
}

private extension Character {
    var isASCIIDigit: Bool {
        self >= "0" && self <= "9"
    }
}
