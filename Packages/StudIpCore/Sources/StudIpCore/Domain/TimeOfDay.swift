//
// TimeOfDay.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Wallclock time without a date component (`HH:mm` form). Used in
// ScheduleSlot/start and ScheduleSlot/end – weekly recurrence has no
// date reference, only weekday + time of day.
//
// Deliberate choices:
// - **No seconds** – Stud.IP delivers only hour+minute per slot,
// seconds would imply false precision.
// - **Sortable** via `Comparable` (HH * 60 + mm).
// - **Codable** with `"HH:mm"` string representation, keeping JSON
// test fixtures readable.
//

import Foundation

/// A time of day without date reference, represented as hour + minute.
///
/// Guaranteed invariants:
/// - `0 <= hour <= 23`
/// - `0 <= minute <= 59`
///
/// Outside this range the initializer returns `nil`.
public struct TimeOfDay: Hashable, Sendable, Comparable, Codable, CustomStringConvertible {
    /// Hour component, 0...23.
    public let hour: Int
    /// Minute component, 0...59.
    public let minute: Int

    /// Creates a time of day; returns `nil` when hour or minute is out of range.
    public init?(hour: Int, minute: Int) {
        guard (0 ... 23).contains(hour), (0 ... 59).contains(minute) else {
            return nil
        }
        self.hour = hour
        self.minute = minute
    }

    /// Midnight (`00:00`). Non-optional, compile-time-known constant –
    /// use as a safe fallback when parsing a wallclock string from
    /// persisted data fails.
    public static let midnight = TimeOfDay(hourUnchecked: 0, minute: 0)

    /// Internal initializer for compile-time-known literals where the
    /// `init?` validation would just add an Optional unwrap with no
    /// runtime value (e.g. `TimeOfDay(hour: 0, minute: 0)`). Crashes
    /// loudly on an out-of-range literal – programmer error, not a
    /// runtime edge case.
    private init(hourUnchecked hour: Int, minute: Int) {
        precondition(
            (0 ... 23).contains(hour) && (0 ... 59).contains(minute),
            "TimeOfDay literal out of range: \(hour):\(minute)"
        )
        self.hour = hour
        self.minute = minute
    }

    /// Parser for Stud.IP's `"HH:mm"` wallclock string. Also accepts a
    /// seconds suffix (`"HH:mm:ss"`) and ignores it – some Stud.IP plugins
    /// append `:00`.
    public init?(parsing wallclock: String) {
        let parts = wallclock.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2,
              let h = Int(parts[0]),
              let m = Int(parts[1])
        else { return nil }
        self.init(hour: h, minute: m)
    }

    /// Number of minutes since midnight (for sorting + rendering).
    public var minutesSinceMidnight: Int {
        self.hour * 60 + self.minute
    }

    /// Zero-padded `HH:mm` representation.
    public var description: String {
        String(format: "%02d:%02d", self.hour, self.minute)
    }

    /// Orders times by minutes since midnight.
    public static func < (lhs: TimeOfDay, rhs: TimeOfDay) -> Bool {
        lhs.minutesSinceMidnight < rhs.minutesSinceMidnight
    }

    // MARK: - Codable

    /// Decodes from a Stud.IP `HH:mm` wallclock string; throws when it cannot be parsed.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let parsed = TimeOfDay(parsing: raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid HH:mm wallclock: '\(raw)'"
            )
        }
        self = parsed
    }

    /// Encodes as an `HH:mm` string.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(self.description)
    }
}
