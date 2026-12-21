//
//  SessionTimingTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  When a session starts, as the overview and the course page say it.
//

@testable import StudApp
import StudIpCore
import XCTest

final class SessionTimingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func event(startingIn offset: TimeInterval, lasting duration: TimeInterval = 5_400) -> Event {
        let start = self.now.addingTimeInterval(offset)
        return Event(
            id: "e",
            orgId: "demo",
            title: "Vorlesung",
            start: start,
            end: start.addingTimeInterval(duration),
            mkdate: self.now,
            chdate: self.now
        )
    }

    func test_aRunningSessionSaysSo() {
        let text = SessionTiming.whenText(for: self.event(startingIn: -600), now: self.now)
        XCTAssertEqual(text, String(localized: "feat.events.detail.ongoing"))
    }

    func test_aSessionLaterTodayCountsDown() {
        let event = self.event(startingIn: 1_800)
        guard Calendar.current.isDate(event.start, inSameDayAs: self.now) else { return }
        let text = SessionTiming.whenText(for: event, now: self.now)
        XCTAssertNotEqual(text, String(localized: "feat.events.detail.ongoing"))
        XCTAssertTrue(text.contains("30"), text)
    }

    func test_aSessionOnAnotherDayNamesTheDay() {
        let event = self.event(startingIn: 3 * 86_400)
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
        XCTAssertEqual(SessionTiming.whenText(for: event, now: self.now), formatter.string(from: event.start))
    }
}
