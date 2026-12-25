//
//  NextEventWidgetTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The model behind the next-event widget. Its files belong to the widget
//  extension and are compiled into this test target as well.
//

import XCTest

final class NextEventWidgetTests: XCTestCase {
    private static let calendar = Calendar.current
    private static let noon = calendar.date(from: DateComponents(year: 2_026, month: 5, day: 4, hour: 12))!

    private func event(_ title: String, start: Date) -> WidgetEventSnapshot {
        WidgetEventSnapshot(courseTitle: title, startDate: start, endDate: start.addingTimeInterval(5_400))
    }

    private func entry(eventCount: Int) -> NextEventEntry {
        NextEventEntry(
            date: Self.noon,
            upcomingEvents: (0 ..< eventCount).map { index in
                self.event("\(index)", start: Self.noon.addingTimeInterval(Double(index) * 7_200))
            },
            isStale: false
        )
    }

    // MARK: - Follow-up events

    func test_followUpEvents_listsWhatComesAfterTheNextEvent() {
        let expected: [(count: Int, medium: [String], large: [String])] = [
            (0, [], []),
            (1, [], []),
            (2, ["1"], ["1"]),
            (3, ["1", "2"], ["1", "2"]),
            (4, ["1", "2"], ["1", "2", "3"]),
            (5, ["1", "2"], ["1", "2", "3", "4"])
        ]
        for (count, medium, large) in expected {
            let entry = self.entry(eventCount: count)
            XCTAssertEqual(entry.followUpEvents(limit: 2).map(\.courseTitle), medium, "\(count) events")
            XCTAssertEqual(entry.followUpEvents(limit: 4).map(\.courseTitle), large, "\(count) events")
        }
    }

    // MARK: - Day and countdown

    func test_day_isRelativeToTheEntry() {
        let entry = self.entry(eventCount: 0)
        func start(inDays days: Int) -> Date {
            Self.calendar.date(byAdding: .day, value: days, to: Self.noon)!
        }
        XCTAssertEqual(entry.day(of: start(inDays: 0)), .today)
        XCTAssertEqual(entry.day(of: start(inDays: 1)), .tomorrow)
        XCTAssertEqual(entry.day(of: start(inDays: 2)), .other)
        XCTAssertEqual(entry.day(of: start(inDays: -1)), .other)
        XCTAssertEqual(entry.withDay("10:15", of: start(inDays: 0)), "10:15")
        XCTAssertNotEqual(entry.withDay("10:15", of: start(inDays: 1)), "10:15")
    }

    func test_countdown_isRelativeToTheEntry() {
        let entry = self.entry(eventCount: 0)
        let soon = Self.noon.addingTimeInterval(45 * 60)
        let far = Self.noon.addingTimeInterval(30 * 3_600)
        XCTAssertEqual(entry.countdown(to: Self.noon), .running)
        XCTAssertEqual(entry.countdown(to: soon), .minutes(until: soon))
        XCTAssertEqual(entry.countdown(to: Self.noon.addingTimeInterval(5.5 * 3_600)), .hours(5))
        XCTAssertEqual(entry.countdown(to: far), .day(far))
    }

    func test_timeline_hasAnEntryOneHourBeforeTheStart() {
        let start = Self.noon.addingTimeInterval(100 * 60)
        let dates = NextEventProvider.entryDates(
            now: Self.noon, events: [self.event("a", start: start)], horizon: 6 * 3_600, calendar: Self.calendar
        )
        XCTAssertTrue(dates.contains(start.addingTimeInterval(-3_600)))
        XCTAssertTrue(dates.contains(start))
        XCTAssertEqual(dates, dates.sorted())
    }
}
