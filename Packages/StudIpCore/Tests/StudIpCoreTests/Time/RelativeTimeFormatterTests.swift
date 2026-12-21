//
//  RelativeTimeFormatterTests.swift
//  StudIpCore / Tests / Time
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Bucket-boundary tests for the relative-time formatter spec.
//

@testable import StudIpCore
import XCTest

final class RelativeTimeFormatterTests: StudIpTestCase {
    // MARK: - Helpers

    private let now: Date = {
        // Sunday, 2026-05-04 14:00:00 UTC – fixed reference for
        // deterministic bucket boundaries. Tests inject `now` explicitly,
        // so there is no wallclock risk.
        var c = DateComponents()
        c.year = 2_026; c.month = 5; c.day = 4
        c.hour = 14; c.minute = 0; c.second = 0
        c.timeZone = TimeZone(identifier: "UTC")
        return Calendar(identifier: .gregorian).date(from: c)!
    }()

    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func bucket(
        secondsAgo: TimeInterval,
        action: RelativeTimeAction = .sent
    ) -> RelativeTimeBucket {
        RelativeTimeFormatter.bucketize(
            date: self.now.addingTimeInterval(-secondsAgo),
            now: self.now,
            action: action,
            calendar: self.calendar
        )
    }

    // MARK: - just-now bucket (< 1 min)

    func test_justNow_atZeroSeconds() {
        XCTAssertEqual(self.bucket(secondsAgo: 0), .justNow(.sent))
    }

    func test_justNow_at59Seconds() {
        XCTAssertEqual(self.bucket(secondsAgo: 59), .justNow(.sent))
    }

    func test_justNow_carriesActionVerb() {
        XCTAssertEqual(self.bucket(secondsAgo: 5, action: .uploaded), .justNow(.uploaded))
        XCTAssertEqual(self.bucket(secondsAgo: 5, action: .downloaded), .justNow(.downloaded))
        XCTAssertEqual(self.bucket(secondsAgo: 5, action: .opened), .justNow(.opened))
        XCTAssertEqual(self.bucket(secondsAgo: 5, action: .received), .justNow(.received))
    }

    func test_justNow_handlesFutureDates() {
        // Server clock skew: date is 30 s in the future → defensively "just now".
        XCTAssertEqual(self.bucket(secondsAgo: -30), .justNow(.sent))
    }

    // MARK: - 15-minute buckets (1..59 min)

    func test_minutesAgo_oneMinute_roundsUpTo15() {
        XCTAssertEqual(self.bucket(secondsAgo: 60), .minutesAgo(15))
    }

    func test_minutesAgo_15min_stillIn15Bucket() {
        XCTAssertEqual(self.bucket(secondsAgo: 15 * 60), .minutesAgo(15))
    }

    func test_minutesAgo_16min_jumpsTo30Bucket() {
        XCTAssertEqual(self.bucket(secondsAgo: 16 * 60), .minutesAgo(30))
    }

    func test_minutesAgo_45min_stillIn45Bucket() {
        XCTAssertEqual(self.bucket(secondsAgo: 45 * 60), .minutesAgo(45))
    }

    func test_minutesAgo_46min_jumpsToOneHour() {
        XCTAssertEqual(self.bucket(secondsAgo: 46 * 60), .hoursAgo(1))
    }

    // MARK: - Hourly (1..23 h)

    func test_hoursAgo_exactlyOneHour() {
        XCTAssertEqual(self.bucket(secondsAgo: 3_600), .hoursAgo(1))
    }

    func test_hoursAgo_floorsToHour() {
        // 1 h 59 min → 1 h
        XCTAssertEqual(self.bucket(secondsAgo: 3_600 + 59 * 60), .hoursAgo(1))
    }

    func test_hoursAgo_2h() {
        XCTAssertEqual(self.bucket(secondsAgo: 2 * 3_600), .hoursAgo(2))
    }

    func test_hoursAgo_23h() {
        XCTAssertEqual(self.bucket(secondsAgo: 23 * 3_600), .hoursAgo(23))
    }

    // MARK: - Yesterday (24..47 h, calendar-day difference = 1)

    func test_yesterday_exactly24Hours() {
        // 24 h before `now` (14:00 UTC) → 2026-05-03 14:00 UTC, calendar-day diff = 1.
        XCTAssertEqual(
            self.bucket(secondsAgo: 24 * 3_600),
            .yesterdayAt(hour: 14, minute: 0)
        )
    }

    func test_yesterday_25Hours_stillYesterday() {
        XCTAssertEqual(
            self.bucket(secondsAgo: 25 * 3_600),
            .yesterdayAt(hour: 13, minute: 0)
        )
    }

    func test_yesterday_carriesHourAndMinute() {
        // 30 h back → 2026-05-03 08:00, i.e. yesterday at 08:00.
        XCTAssertEqual(
            self.bucket(secondsAgo: 30 * 3_600),
            .yesterdayAt(hour: 8, minute: 0)
        )
    }

    // MARK: - 2..6 days

    func test_daysAgo_2Days() {
        XCTAssertEqual(self.bucket(secondsAgo: 2 * 86_400), .daysAgo(2))
    }

    func test_daysAgo_6Days() {
        XCTAssertEqual(self.bucket(secondsAgo: 6 * 86_400), .daysAgo(6))
    }

    // MARK: - ≥ 7 days → absolute

    func test_absoluteDateTime_at7Days() {
        let date = self.now.addingTimeInterval(-7 * 86_400)
        XCTAssertEqual(
            self.bucket(secondsAgo: 7 * 86_400),
            .absoluteDateTime(date)
        )
    }

    func test_absoluteDateTime_atOneYear() {
        let date = self.now.addingTimeInterval(-365 * 86_400)
        XCTAssertEqual(
            self.bucket(secondsAgo: 365 * 86_400),
            .absoluteDateTime(date)
        )
    }
}
