//
//  NotificationDispatcherTests.swift
//  StudIpPlatformTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The "something new" notification: which title and body a set of
//  activities produces, that the lock screen only ever sees course titles
//  and a count, and that nothing is posted without permission, without
//  activities, or for an account that was signed out meanwhile.
//

import StudIpCore
@testable import StudIpPlatform
import UserNotifications
import XCTest

final class NotificationDispatcherTests: XCTestCase {
    private static let orgId = "org"

    // MARK: - Body

    func test_body_noCourse_usesTheGenericForm() async {
        let body = await self.dispatcher().makeBody(courseCount: 0, courseTitles: [])
        XCTAssertEqual(body, "none")
    }

    func test_body_oneCourse_namesIt() async {
        let body = await self.dispatcher().makeBody(courseCount: 1, courseTitles: ["Analysis"])
        XCTAssertEqual(body, "single:Analysis")
    }

    func test_body_twoOrThreeCourses_listsThem() async {
        let dispatcher = self.dispatcher()
        let two = await dispatcher.makeBody(courseCount: 2, courseTitles: ["A", "B"])
        let three = await dispatcher.makeBody(courseCount: 3, courseTitles: ["A", "B", "C"])
        XCTAssertEqual(two, "few:A|B")
        XCTAssertEqual(three, "few:A|B|C")
    }

    func test_body_manyCourses_collapsesToACount() async {
        let body = await self.dispatcher().makeBody(courseCount: 4, courseTitles: ["A", "B", "C", "D"])
        XCTAssertEqual(body, "many:4")
    }

    /// Naming only the known courses would hide that others are affected.
    func test_body_notEveryCourseKnown_fallsBackToTheCount() async {
        let dispatcher = self.dispatcher()
        let one = await dispatcher.makeBody(courseCount: 1, courseTitles: [])
        let two = await dispatcher.makeBody(courseCount: 2, courseTitles: ["A"])
        XCTAssertEqual(one, "many:1")
        XCTAssertEqual(two, "many:2")
    }

    // MARK: - Course order and titles

    func test_courseIds_distinct_newestActivityFirst() {
        let ids = NotificationDispatcher.courseIdsByRecency([
            Self.activity("1", course: "old", at: 10),
            Self.activity("2", course: nil, at: 40),
            Self.activity("3", course: "new", at: 30),
            Self.activity("4", course: "old", at: 20)
        ])
        XCTAssertEqual(ids, ["new", "old"])
    }

    func test_courseTitles_areDisplayCleaned_keepOrder_andSkipUnknown() async {
        let courses = StubCourseRepository([
            Course(id: "c-1", orgId: Self.orgId, title: "Vorlesung: 4711 Analysis"),
            Course(id: "c-2", orgId: Self.orgId, title: "Logik")
        ])
        let dispatcher = self.dispatcher(courses: courses)

        let titles = await dispatcher.resolveCourseTitles(ids: ["c-2", "gone", "c-1"], orgId: Self.orgId)

        XCTAssertEqual(titles, ["Logik", EventTitleCleaner.clean("Vorlesung: 4711 Analysis")])
    }

    // MARK: - Post

    func test_notify_postsOneSummary_withCountAndCourseNames_only() async throws {
        let center = FakeNotificationCenter()
        let courses = StubCourseRepository([
            Course(id: "c-1", orgId: Self.orgId, title: "Analysis"),
            Course(id: "c-2", orgId: Self.orgId, title: "Logik")
        ])
        let dispatcher = self.dispatcher(center: center, courses: courses)

        let posted = await dispatcher.notifyAboutActivities([
            Self.activity("1", course: "c-1", at: 30),
            Self.activity("2", course: "c-2", at: 20),
            Self.activity("3", course: "c-1", at: 10)
        ], orgId: Self.orgId)

        XCTAssertTrue(posted)
        let request = try XCTUnwrap(center.posted.first)
        XCTAssertEqual(center.posted.count, 1)
        XCTAssertEqual(request.content.title, "title:3")
        XCTAssertEqual(request.content.body, "few:Analysis|Logik")
        XCTAssertEqual(request.content.threadIdentifier, NotificationDispatcher.activityThread)
        XCTAssertEqual(request.content.userInfo as? [String: String], ["type": "activity.new", "orgId": Self.orgId])
        XCTAssertNil(request.trigger)
    }

    func test_notify_withoutPermission_postsNothing() async {
        for status in [UNAuthorizationStatus.denied, .notDetermined] {
            let center = FakeNotificationCenter(status: status)
            let posted = await self.dispatcher(center: center)
                .notifyAboutActivities([Self.activity("1", course: nil, at: 1)], orgId: Self.orgId)
            XCTAssertFalse(posted)
            XCTAssertTrue(center.posted.isEmpty, "status \(status.rawValue)")
        }
    }

    func test_notify_noActivities_postsNothing_andAsksNothing() async {
        let center = FakeNotificationCenter()
        let posted = await self.dispatcher(center: center).notifyAboutActivities([], orgId: Self.orgId)
        XCTAssertFalse(posted)
        XCTAssertTrue(center.posted.isEmpty)
        XCTAssertEqual(center.statusReadCount, 0)
    }

    func test_notify_signedOutMeanwhile_postsNothing() async {
        let center = FakeNotificationCenter()
        let posted = await self.dispatcher(center: center).notifyAboutActivities(
            [Self.activity("1", course: nil, at: 1)],
            orgId: Self.orgId,
            isStillCurrent: { false }
        )
        XCTAssertFalse(posted)
        XCTAssertTrue(center.posted.isEmpty)
    }

    func test_isAuthorized_followsTheSystemStatus() async {
        let center = FakeNotificationCenter(status: .provisional)
        let dispatcher = self.dispatcher(center: center)
        let provisional = await dispatcher.isAuthorized()
        center.setStatus(.denied)
        let denied = await dispatcher.isAuthorized()
        XCTAssertTrue(provisional)
        XCTAssertFalse(denied)
    }

    // MARK: - Helpers

    private static func activity(_ id: String, course: String?, at seconds: TimeInterval) -> Activity {
        Activity(id: id, courseId: course, activityType: "documents", mkdate: Date(timeIntervalSince1970: seconds))
    }

    private func dispatcher(
        center: any UserNotificationCenterProtocol = FakeNotificationCenter(),
        courses: any CourseRepository = StubCourseRepository()
    ) -> NotificationDispatcher {
        NotificationDispatcher(center: center, courseRepository: courses, strings: markerNotificationStrings)
    }
}
