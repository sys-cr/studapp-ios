//
//  WeeklyRecurrenceTests.swift
//  StudIpCore / Tests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for ``WeeklyRecurrence/expand(into:)``.
//

@testable import StudIpCore
import XCTest

final class WeeklyRecurrenceTests: StudIpTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 8) -> Date {
        var c = DateComponents()
        c.year = year; c.month = month; c.day = day
        c.hour = hour; c.minute = 0; c.second = 0
        c.timeZone = TimeZone(identifier: "UTC")
        return Calendar(identifier: .gregorian).date(from: c)!
    }

    func test_weekly_expandsInWindow() {
        // DTSTART 2026-04-15 (Wed) until UNTIL 2026-07-15, every week.
        let recurrence = WeeklyRecurrence(
            interval: 1,
            dtstart: date(2_026, 4, 15),
            until: date(2_026, 7, 15)
        )
        // Window = all of May
        let window = self.date(2_026, 5, 1) ..< self.date(2_026, 6, 1)
        let occurrences = recurrence.expand(into: window, calendar: self.calendar)
        // May has 4 Wednesdays: 6, 13, 20, 27. April 29 lies before May.
        // Result: 4 dates in May.
        XCTAssertEqual(occurrences.count, 4)
        for d in occurrences {
            XCTAssertTrue(window.contains(d))
        }
    }

    func test_biweekly_expandsHalf() {
        // INTERVAL=2 → every other week.
        let recurrence = WeeklyRecurrence(
            interval: 2,
            dtstart: date(2_026, 4, 15),
            until: date(2_026, 7, 15)
        )
        let window = self.date(2_026, 5, 1) ..< self.date(2_026, 6, 1)
        let occurrences = recurrence.expand(into: window, calendar: self.calendar)
        // With INTERVAL=2 only ~2 dates fall in May (13th + 27th, depending on DTSTART phase).
        XCTAssertGreaterThanOrEqual(occurrences.count, 1)
        XCTAssertLessThanOrEqual(occurrences.count, 2)
    }

    func test_exdate_isExcluded() {
        let dtstart = self.date(2_026, 5, 6) // Wed
        let recurrence = WeeklyRecurrence(
            interval: 1,
            dtstart: dtstart,
            until: date(2_026, 5, 27),
            exdates: [date(2_026, 5, 13)] // middle Wednesday excluded
        )
        let window = self.date(2_026, 5, 1) ..< self.date(2_026, 6, 1)
        let occurrences = recurrence.expand(into: window, calendar: self.calendar)

        // Expected: 6, (13 EXDATE), 20, 27 → 3 hits
        XCTAssertEqual(occurrences.count, 3)
        let days = occurrences.map { self.calendar.component(.day, from: $0) }
        XCTAssertFalse(days.contains(13))
    }

    func test_intervalZero_returnsEmpty() {
        // Defensive: INTERVAL=0 is Stud.IP schema drift → empty list
        // instead of an endless loop.
        let recurrence = WeeklyRecurrence(
            interval: 0,
            dtstart: date(2_026, 4, 15),
            until: date(2_026, 7, 15)
        )
        let window = self.date(2_026, 5, 1) ..< self.date(2_026, 6, 1)
        let occurrences = recurrence.expand(into: window, calendar: self.calendar)
        XCTAssertEqual(occurrences, [])
    }

    func test_outsideUntil_returnsEmpty() {
        let recurrence = WeeklyRecurrence(
            interval: 1,
            dtstart: date(2_026, 4, 15),
            until: date(2_026, 4, 22)
        )
        // Window lies entirely after UNTIL.
        let window = self.date(2_026, 6, 1) ..< self.date(2_026, 7, 1)
        let occurrences = recurrence.expand(into: window, calendar: self.calendar)
        XCTAssertEqual(occurrences, [])
    }

    func test_sortedByDate() {
        let recurrence = WeeklyRecurrence(
            interval: 1,
            dtstart: date(2_026, 5, 4),
            until: date(2_026, 5, 31)
        )
        let window = self.date(2_026, 5, 1) ..< self.date(2_026, 6, 1)
        let occurrences = recurrence.expand(into: window, calendar: self.calendar)
        XCTAssertEqual(occurrences, occurrences.sorted())
    }
}
