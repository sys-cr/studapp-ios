//
//  SessionEpochPublishTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A widget publish that belongs to a sync started before the logout must
//  not put the previous account's events back into the app group after the
//  teardown cleared it.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class SessionEpochPublishTests: XCTestCase {
    override func tearDown() async throws {
        WidgetAppGroupWriter.clear()
        try await super.tearDown()
    }

    func test_widgetPublish_startedBeforeLogout_writesNothing() async {
        let epoch = SessionEpoch()
        let startedIn = epoch.current
        WidgetAppGroupWriter.clear()

        // Logout: the epoch advances first, then the widget cache is cleared.
        epoch.advance()
        WidgetAppGroupWriter.clear()
        await WidgetAppGroupWriter.publishUpcomingEvents(
            orgId: "org", repository: OneEventRepository(), syncedAt: Date(), epoch: startedIn, sessionEpoch: epoch
        )

        XCTAssertFalse(WidgetAppGroupWriter.hasPublishedEvents)
    }

    /// Baseline: within the same session the publish does write, so the
    /// test above fails for the right reason.
    func test_widgetPublish_inCurrentSession_writes() async {
        let epoch = SessionEpoch()
        WidgetAppGroupWriter.clear()

        await WidgetAppGroupWriter.publishUpcomingEvents(
            orgId: "org", repository: OneEventRepository(), syncedAt: Date(), epoch: epoch.current,
            sessionEpoch: epoch
        )

        XCTAssertTrue(WidgetAppGroupWriter.hasPublishedEvents)
    }

    /// A failed sync still publishes the cached events but leaves the
    /// freshness stamp alone, so the widget can flag the data as stale.
    func test_widgetPublish_withoutSuccessfulSync_keepsTheFreshnessStamp() async {
        let epoch = SessionEpoch()
        WidgetAppGroupWriter.clear()
        let syncedAt = Date(timeIntervalSince1970: 1_792_000_000)

        await WidgetAppGroupWriter.publishUpcomingEvents(
            orgId: "org", repository: OneEventRepository(), syncedAt: syncedAt, epoch: epoch.current,
            sessionEpoch: epoch
        )
        XCTAssertEqual(WidgetAppGroupWriter.freshnessStamp, syncedAt)

        await WidgetAppGroupWriter.publishUpcomingEvents(
            orgId: "org", repository: OneEventRepository(), syncedAt: nil, epoch: epoch.current, sessionEpoch: epoch
        )
        XCTAssertTrue(WidgetAppGroupWriter.hasPublishedEvents)
        XCTAssertEqual(WidgetAppGroupWriter.freshnessStamp, syncedAt)
    }

    func test_widgetPublish_neverSynced_hasNoFreshnessStamp() async {
        let epoch = SessionEpoch()
        WidgetAppGroupWriter.clear()

        await WidgetAppGroupWriter.publishUpcomingEvents(
            orgId: "org", repository: OneEventRepository(), syncedAt: nil, epoch: epoch.current, sessionEpoch: epoch
        )

        XCTAssertTrue(WidgetAppGroupWriter.hasPublishedEvents)
        XCTAssertNil(WidgetAppGroupWriter.freshnessStamp)
    }

    /// The widget draws each event with its course colour; the writer hands
    /// over the course's colour group next to the title.
    func test_widgetPublish_carriesTheCourseColourGroup() async throws {
        let epoch = SessionEpoch()
        WidgetAppGroupWriter.clear()

        await WidgetAppGroupWriter.publishUpcomingEvents(
            orgId: "org", repository: OneEventRepository(), courseRepository: OneCourseRepository(),
            syncedAt: Date(), epoch: epoch.current, sessionEpoch: epoch
        )

        let data = try XCTUnwrap(UserDefaults(suiteName: "group.de.studapp2.open")?.data(forKey: "widget.next_events"))
        let items = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(items.first?["colorGroup"] as? Int, 5)
    }
}

/// Holds one course with colour group 5.
private actor OneCourseRepository: CourseRepository {
    private let course = Course(id: "c-1", orgId: "org", title: "Lecture", colorGroup: 5)

    func upsert(_: Course) async throws {}
    func upsertAll(_: [Course]) async throws {}
    func find(id _: String, orgId _: String) async throws -> Course? {
        self.course
    }

    func all(forOrgId _: String) async throws -> [Course] {
        [self.course]
    }

    func forSemester(_: String, orgId _: String) async throws -> [Course] {
        [self.course]
    }

    func replaceAllForSemester(_: String, orgId _: String, with _: [Course]) async throws {}
    func updateColorGroup(_: Int, id _: String, orgId _: String) async throws {}
    func deleteAll(forOrgId _: String) async throws {}
}

/// Holds one event an hour from now.
private actor OneEventRepository: EventRepository {
    private let event: Event = {
        let start = Date().addingTimeInterval(3_600)
        return Event(
            id: "e-1", orgId: "org", courseId: "c-1", title: "Lecture",
            start: start, end: start.addingTimeInterval(5_400), mkdate: Date(), chdate: Date()
        )
    }()

    func upsert(_: Event) async throws {}
    func upsertAll(_: [Event]) async throws {}
    func reconcileAll(_: [Event], orgId _: String) async throws {}
    func find(id _: String, orgId _: String) async throws -> Event? {
        self.event
    }

    func all(forOrgId _: String) async throws -> [Event] {
        [self.event]
    }

    func inRange(_: ClosedRange<Date>, orgId _: String) async throws -> [Event] {
        [self.event]
    }

    func forCourse(_: String, orgId _: String) async throws -> [Event] {
        []
    }

    func deleteAll(forOrgId _: String) async throws {}
}
