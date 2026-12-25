//
//  EventsDaySectionTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Locks down the day-grouping + future/past time-split rules that
//  feed both `EventsView.timelineList` and `CourseSchedulePlanView.
//  timelineList`. Shared logic, shared test fixture.
//

@testable import StudIpCore
import XCTest

final class EventsDaySectionTests: StudIpTestCase {
    // MARK: - Fixture

    private static let berlinCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return cal
    }()

    private static let now: Date = {
        var components = DateComponents()
        components.year = 2_026
        components.month = 5
        components.day = 24
        components.hour = 12
        components.timeZone = TimeZone(identifier: "Europe/Berlin")
        return berlinCalendar.date(from: components)!
    }()

    private static var cal: Calendar {
        berlinCalendar
    }

    private static func event(id: String, hoursOffset: Int, durationHours: Int = 2) -> Event {
        let start = Self.cal.date(byAdding: .hour, value: hoursOffset, to: Self.now)!
        let end = Self.cal.date(byAdding: .hour, value: durationHours, to: start)!
        return Event(
            id: id,
            orgId: "dev",
            title: "Event-\(id)",
            start: start,
            end: end,
            mkdate: start,
            chdate: start
        )
    }

    // MARK: - grouping

    /// East of Greenwich local midnight is still the day before in GMT.
    func test_grouping_idNamesTheLocalDay() {
        let sections = EventsDaySection.grouping(
            [Self.event(id: "today", hoursOffset: 1)], relativeTo: Self.now, in: Self.cal
        )
        XCTAssertEqual(sections.map(\.id), ["2026-05-24"])
    }

    func test_grouping_putsEachEventIntoItsDay_sortedAscendingByStart() {
        // Tomorrow (2026-05-25 Berlin): 09:00 + 14:00 → both same day.
        // 09:00 = now + 21h, 14:00 = now + 26h (now = 2026-05-24 12:00).
        let events = [
            Self.event(id: "tomorrow-late", hoursOffset: 26),
            Self.event(id: "today-noon", hoursOffset: 0),
            Self.event(id: "tomorrow-early", hoursOffset: 21)
        ]
        let sections = EventsDaySection.grouping(events, relativeTo: Self.now, in: Self.cal)
        XCTAssertEqual(sections.count, 2)
        XCTAssertEqual(sections[0].events.map(\.id), ["today-noon"])
        XCTAssertEqual(
            sections[1].events.map(\.id),
            ["tomorrow-early", "tomorrow-late"],
            "events within a day sort ascending by start"
        )
    }

    func test_grouping_bucketsToday_tomorrow_yesterday_other() {
        // Hour offsets chosen so each event safely lands on the
        // expected weekday (no edge-of-day rounding from `now = 12:00`).
        let events = [
            Self.event(id: "today", hoursOffset: 1),
            Self.event(id: "tomorrow", hoursOffset: 22),
            Self.event(id: "yesterday", hoursOffset: -16),
            Self.event(id: "next-week", hoursOffset: 24 * 7 + 1)
        ]
        let sections = EventsDaySection.grouping(events, relativeTo: Self.now, in: Self.cal)
        let bucketsById = Dictionary(
            uniqueKeysWithValues: sections.flatMap { section in
                section.events.map { ($0.id, section.bucket) }
            }
        )
        XCTAssertEqual(bucketsById["today"], .today)
        XCTAssertEqual(bucketsById["tomorrow"], .tomorrow)
        XCTAssertEqual(bucketsById["yesterday"], .yesterday)
        XCTAssertEqual(bucketsById["next-week"], .other)
    }

    func test_grouping_returnsEmpty_forEmptyInput() {
        let sections = EventsDaySection.grouping([], relativeTo: Self.now, in: Self.cal)
        XCTAssertTrue(sections.isEmpty)
    }

    // MARK: - splitByTime

    func test_splitByTime_partitionsAcrossNow_andSuffixesIds() {
        let events = [
            Self.event(id: "ongoing", hoursOffset: -1, durationHours: 2),
            Self.event(id: "later-today", hoursOffset: 5),
            Self.event(id: "earlier-today", hoursOffset: -4, durationHours: 1),
            Self.event(id: "tomorrow", hoursOffset: 24 + 9)
        ]
        let sections = EventsDaySection.grouping(events, relativeTo: Self.now, in: Self.cal)
        let buckets = EventsDaySection.splitByTime(sections, now: Self.now)

        let futureIds = buckets.future.flatMap { $0.events.map(\.id) }
        let pastIds = buckets.past.flatMap { $0.events.map(\.id) }
        XCTAssertEqual(Set(futureIds), ["ongoing", "later-today", "tomorrow"])
        XCTAssertEqual(Set(pastIds), ["earlier-today"])

        XCTAssertTrue(
            buckets.future.allSatisfy { $0.id.hasSuffix("::future") },
            "future section ids must be ::future-suffixed"
        )
        XCTAssertTrue(
            buckets.past.allSatisfy { $0.id.hasSuffix("::past") },
            "past section ids must be ::past-suffixed"
        )
    }

    func test_splitByTime_sortsPastMostRecentFirst() {
        let events = [
            Self.event(id: "today-past", hoursOffset: -4, durationHours: 1),
            Self.event(id: "yesterday-past", hoursOffset: -24 - 4, durationHours: 1),
            Self.event(id: "two-days-past", hoursOffset: -48 - 4, durationHours: 1)
        ]
        let sections = EventsDaySection.grouping(events, relativeTo: Self.now, in: Self.cal)
        let buckets = EventsDaySection.splitByTime(sections, now: Self.now)
        let pastDayOrder = buckets.past.map(\.day)
        // most recent first → days strictly descending
        XCTAssertEqual(pastDayOrder, pastDayOrder.sorted(by: >))
    }

    func test_splitByTime_emptyInput_returnsEmptyBuckets() {
        let buckets = EventsDaySection.splitByTime([], now: Self.now)
        XCTAssertTrue(buckets.future.isEmpty)
        XCTAssertTrue(buckets.past.isEmpty)
    }
}
