//
//  EventsExportTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The calendar file holds what the events list shows.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class EventsExportTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func event(_ id: String, startsIn hours: Double, isCancelled: Bool = false) -> Event {
        let start = Self.now.addingTimeInterval(hours * 3_600)
        return Event(
            id: id, orgId: "org", title: "TISS26.413 Logik", start: start, end: start.addingTimeInterval(3_600),
            mkdate: Self.now, chdate: Self.now, isCancelled: isCancelled
        )
    }

    func test_pastEvents_areExportedOnlyWhileTheListShowsThem() {
        let events = [self.event("past", startsIn: -48), self.event("next", startsIn: 24)]
        XCTAssertEqual(EventsView.exportedEvents(events, showPast: false, now: Self.now).map(\.id), ["next"])
        XCTAssertEqual(EventsView.exportedEvents(events, showPast: true, now: Self.now).map(\.id), ["next", "past"])
    }

    func test_duplicatesOfTheServer_areExportedOnce() {
        let event = self.event("a", startsIn: 24)
        XCTAssertEqual(EventsView.exportedEvents([event, event], showPast: false, now: Self.now).count, 1)
    }

    func test_cancelledSession_isMarkedInTheFile() {
        let exported = EventsView.exportedEvents(
            [self.event("a", startsIn: 24, isCancelled: true)], showPast: false, now: Self.now
        )
        XCTAssertTrue(
            ICalendarDocument.build(events: exported).contains("SUMMARY:Logik (\(CancelledSessionMark.spokenPrefix))")
        )
    }
}
