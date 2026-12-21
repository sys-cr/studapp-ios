//
// BlubberRange.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// The locally known history of a Blubber channel is a set of closed time
// windows, not a page number. Two windows that do not touch enclose a gap
// the UI renders as "load older messages"; a window is only ever closed by
// a server response that covered it completely.
//

import Foundation

/// A closed time window `[from, to]` of a channel's history.
public struct BlubberRange: Hashable, Sendable, Codable {
    /// Start of the window (inclusive).
    public let from: Date
    /// End of the window (inclusive).
    public let to: Date

    /// Creates a window; reversed bounds are normalised.
    public init(from: Date, to: Date) {
        self.from = min(from, to)
        self.to = max(from, to)
    }

    /// Whether `date` lies inside the window, bounds included.
    public func contains(_ date: Date) -> Bool {
        date >= self.from && date <= self.to
    }
}

/// Sorted, disjoint set of ``BlubberRange`` windows for one channel.
public struct BlubberRangeSet: Hashable, Sendable, Codable {
    /// Windows sorted oldest first; never overlapping.
    public private(set) var ranges: [BlubberRange] = []

    /// Creates an empty set.
    public init() {}

    /// `true` when no history is known.
    public var isEmpty: Bool {
        self.ranges.isEmpty
    }

    /// Start of the oldest window.
    public var oldest: Date? {
        self.ranges.first?.from
    }

    /// End of the newest window.
    public var newest: Date? {
        self.ranges.last?.to
    }

    /// Inserts a window, merging every window it overlaps or touches.
    ///
    /// `tolerance` bridges the one-second seam a strict `filter[before]`
    /// leaves between two adjacent server pages.
    public mutating func insert(_ range: BlubberRange, tolerance: TimeInterval = 1) {
        var merged = range
        var rest: [BlubberRange] = []
        for existing in self.ranges {
            if Self.touches(existing, merged, tolerance: tolerance) {
                merged = BlubberRange(from: min(existing.from, merged.from), to: max(existing.to, merged.to))
            } else {
                rest.append(existing)
            }
        }
        rest.append(merged)
        self.ranges = rest.sorted { $0.from < $1.from }
    }

    /// The open intervals between consecutive windows.
    public func gaps() -> [BlubberRange] {
        zip(self.ranges, self.ranges.dropFirst()).map { BlubberRange(from: $0.to, to: $1.from) }
    }

    /// Whether some window contains `date`.
    public func covers(_ date: Date) -> Bool {
        self.ranges.contains { $0.contains(date) }
    }

    /// Drops history older than `date`; a window straddling it is clipped.
    public mutating func trim(olderThan date: Date) {
        self.ranges = self.ranges.compactMap { range in
            if range.to < date { return nil }
            if range.from < date { return BlubberRange(from: date, to: range.to) }
            return range
        }
    }

    private static func touches(_ lhs: BlubberRange, _ rhs: BlubberRange, tolerance: TimeInterval) -> Bool {
        lhs.from <= rhs.to.addingTimeInterval(tolerance) && rhs.from <= lhs.to.addingTimeInterval(tolerance)
    }
}
