//
//  RelativeTimeFormatter.swift
//  StudIpCore / Time
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Time-bucket formatter for message and file timestamps.
//
//  Specification:
//    < 1 min        → "just [action]"           – verb depends on context
//    1..59 min      → 15-min buckets            – "15/30/45 min ago"
//    1..23 h        → hourly                    – "1 h ago" / "17 h ago"
//    24..47 h       → "yesterday, HH:mm"
//    2..6 days      → "X days ago"
//    ≥ 7 days       → absolute date + time
//
//  Intentional design decisions:
//    - **Pure date logic in StudIpCore** (platform-neutral, testable
//      without `XCTestExpectation` and without SwiftUI). Localization
//      happens in the StudIpUI wrapper via the ``RelativeTimeBucket``
//      enum – no PII, no display-text strings here.
//    - **Round up** in the minute buckets: 1–15 min → 15 min, 16–30
//      → 30, 31–45 → 45, 46–59 → 1 h. That means a 1-minute-old message
//      shows "15 min ago" – intentionally pessimistic ("at least"
//      reading) so the user is never surprised that a message
//      "is older than it looked".
//    - **"just"** = strictly < 1 min (60 s). Sufficient because a UI
//      refresh kicks in immediately after sending anyway.
//

import Foundation

/// Action context for the "just [verb]" display in the first bucket.
public enum RelativeTimeAction: Sendable, Equatable, Hashable {
    case sent
    case uploaded
    case downloaded
    case opened
    /// Action-neutral past text (default for inbox receive timestamps –
    /// the user did not "do" the message themselves).
    case received
}

/// Classified result of ``RelativeTimeFormatter/bucketize(date:now:action:calendar:)``.
///
/// The UI layer (`StudAppRelativeTimestamp` in `StudIpUI`) translates
/// each case into localized text – the formatter itself is string-free
/// so pure logic stays testable and it does not introduce a
/// `Localizable.xcstrings` dependency from `StudIpCore`.
public enum RelativeTimeBucket: Sendable, Equatable {
    /// `< 1 min` – "just [action]" with action-specific verb.
    case justNow(RelativeTimeAction)

    /// `1..59 min` – rounded up to a multiple of 15 minutes.
    /// Guaranteed one of `{15, 30, 45}`.
    case minutesAgo(Int)

    /// `1..23 h` – hourly.
    /// Guaranteed `1 <= value <= 23`.
    case hoursAgo(Int)

    /// `24..47 h` – calendar day = `now - 1 day`. Carries hour + minute
    /// for the `yesterday, HH:mm` display.
    case yesterdayAt(hour: Int, minute: Int)

    /// `2..6 days` ago (calendar-day difference).
    /// Guaranteed `2 <= value <= 6`.
    case daysAgo(Int)

    /// `≥ 7 days` ago – UI renders with the system `Date.FormatStyle`
    /// in the user locale.
    case absoluteDateTime(Date)
}

/// Pure function: classifies a `Date` into a ``RelativeTimeBucket``.
public enum RelativeTimeFormatter {
    /// Rounds up to the next 15-minute multiple:
    ///   1..15 min → 15
    ///  16..30 min → 30
    ///  31..45 min → 45
    ///  46..59 min → 60 (= 1 h)
    private static func quarterHours(_ elapsed: TimeInterval) -> RelativeTimeBucket {
        switch Int(elapsed / 60) {
        case 0 ... 15: .minutesAgo(15)
        case 16 ... 30: .minutesAgo(30)
        case 31 ... 45: .minutesAgo(45)
        default: .hoursAgo(1)
        }
    }

    /// Classifies `date` relative to `now` into the matching bucket.
    ///
    /// - Parameters:
    ///   - date: The point in time to display (e.g.
    ///     `Message.mkdate`, `FileRef.lastOpenedAt`).
    ///   - now: Current point in time. Default `Date()`. Tests inject
    ///     fixed values here for deterministic bucket boundaries.
    ///   - action: Action context for the `< 1 min` display.
    ///   - calendar: Calendar for the day difference (yesterday /
    ///     daysAgo). Default `Calendar.current`.
    public static func bucketize(
        date: Date,
        now: Date = Date(),
        action: RelativeTimeAction,
        calendar: Calendar = .current
    ) -> RelativeTimeBucket {
        let elapsed = now.timeIntervalSince(date)

        // Negative elapsed values (date in the future, e.g. due to clock
        // skew between server and client) we defensively show as "just"
        // – anything else would be confusing ("−3 min ago").
        if elapsed < 60 {
            return .justNow(action)
        }

        if elapsed < 3_600 {
            return self.quarterHours(elapsed)
        }

        if elapsed < 86_400 {
            // Hourly, rounded down (so e.g. 1:01 → 1 h, 1:59 → 1 h, 2:00 → 2 h).
            let hours = max(1, min(23, Int(elapsed / 3_600)))
            return .hoursAgo(hours)
        }

        // Calendar-based from here on (24 h+).
        let dayDiff = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: date),
            to: calendar.startOfDay(for: now)
        ).day ?? 0

        if dayDiff == 1 {
            let hm = calendar.dateComponents([.hour, .minute], from: date)
            return .yesterdayAt(hour: hm.hour ?? 0, minute: hm.minute ?? 0)
        }

        if dayDiff >= 2, dayDiff <= 6 {
            return .daysAgo(dayDiff)
        }

        return .absoluteDateTime(date)
    }
}
