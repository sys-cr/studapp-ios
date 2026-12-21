//
//  SessionReminderPlanTests.swift
//  StudIpCoreTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore
import XCTest

final class SessionReminderPlanTests: StudIpTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let hour: TimeInterval = 3_600

    private func session(
        _ id: String,
        startsIn offset: TimeInterval,
        title: String = "Mediävistik II",
        location: String? = "A310",
        cancelled: Bool = false
    ) -> Event {
        let start = self.now.addingTimeInterval(offset)
        return Event(
            id: id, orgId: "nord", title: title, location: location,
            start: start, end: start.addingTimeInterval(5_400),
            mkdate: self.now, chdate: self.now, isCancelled: cancelled
        )
    }

    func test_firesLeadTimeBeforeStart() {
        let plan = SessionReminderPlan.reminders(
            for: [self.session("a", startsIn: 2 * self.hour)],
            now: self.now,
            leadTime: .minutes30
        )

        XCTAssertEqual(plan.map(\.eventId), ["a"])
        XCTAssertEqual(plan.first?.fireDate, self.now.addingTimeInterval(1.5 * self.hour))
        XCTAssertEqual(plan.first?.leadTime, .minutes30)
        XCTAssertEqual(plan.first?.location, "A310")
    }

    func test_skipsCancelledSessions() {
        let plan = SessionReminderPlan.reminders(
            for: [self.session("a", startsIn: 2 * self.hour, cancelled: true)],
            now: self.now,
            leadTime: .minutes10
        )

        XCTAssertTrue(plan.isEmpty)
    }

    func test_skipsSessionsWhoseReminderTimeHasPassed() {
        let plan = SessionReminderPlan.reminders(
            for: [self.session("soon", startsIn: 20 * 60), self.session("later", startsIn: 2 * self.hour)],
            now: self.now,
            leadTime: .minutes30
        )

        XCTAssertEqual(plan.map(\.eventId), ["later"])
    }

    func test_onlyPlansTwoWeeksAhead() {
        let plan = SessionReminderPlan.reminders(
            for: [
                self.session("in", startsIn: 13 * 24 * self.hour),
                self.session("out", startsIn: 15 * 24 * self.hour)
            ],
            now: self.now,
            leadTime: .hour1
        )

        XCTAssertEqual(plan.map(\.eventId), ["in"])
    }

    func test_capsAtLimit_keepingTheEarliest() {
        let events = (0 ..< 80).reversed().map { self.session("e\($0)", startsIn: self.hour + Double($0) * 60 * 60) }

        let plan = SessionReminderPlan.reminders(for: events, now: self.now, leadTime: .minutes10)

        XCTAssertEqual(plan.count, SessionReminderPlan.maxCount)
        XCTAssertEqual(plan.first?.eventId, "e0")
        XCTAssertEqual(plan.map(\.fireDate), plan.map(\.fireDate).sorted())
    }

    func test_cleansTitleAndDropsEmptyLocation() {
        let plan = SessionReminderPlan.reminders(
            for: [self.session("a", startsIn: 2 * self.hour, title: "Vorlesung: Mediävistik II", location: " ")],
            now: self.now,
            leadTime: .minutes30
        )

        XCTAssertEqual(plan.first?.title, EventTitleCleaner.clean("Vorlesung: Mediävistik II"))
        XCTAssertNil(plan.first?.location)
    }

    func test_duplicateIds_planOnce() {
        let plan = SessionReminderPlan.reminders(
            for: [self.session("a", startsIn: 2 * self.hour), self.session("a", startsIn: 2 * self.hour)],
            now: self.now,
            leadTime: .minutes30
        )

        XCTAssertEqual(plan.count, 1)
    }

    func test_leadTime_fromStoredMinutes_fallsBackToThirty() {
        XCTAssertEqual(SessionReminderLeadTime(rawValue: 10), .minutes10)
        XCTAssertEqual(SessionReminderLeadTime(storedMinutes: 60), .hour1)
        XCTAssertEqual(SessionReminderLeadTime(storedMinutes: 7), .minutes30)
    }
}
