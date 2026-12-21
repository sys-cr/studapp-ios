//
//  NotificationTestDoubles.swift
//  StudIpPlatformTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Shared stand-ins for the notification tests: a notification center
//  with a settable permission that records what was posted, and a course
//  store held in a dictionary.
//

import Foundation
import StudIpCore
@testable import StudIpPlatform
import UserNotifications

/// Notification center with a fixed authorisation status; records posts.
final class FakeNotificationCenter: UserNotificationCenterProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var status: UNAuthorizationStatus
    private var requests: [UNNotificationRequest] = []
    private var statusReads = 0

    init(status: UNAuthorizationStatus = .authorized) {
        self.status = status
    }

    /// Everything handed to `add`, oldest first.
    var posted: [UNNotificationRequest] {
        self.lock.withLock { self.requests }
    }

    /// How often the permission was asked for.
    var statusReadCount: Int {
        self.lock.withLock { self.statusReads }
    }

    func setStatus(_ status: UNAuthorizationStatus) {
        self.lock.withLock { self.status = status }
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        self.lock.withLock {
            self.statusReads += 1
            return self.status
        }
    }

    func requestAuthorization(options _: UNAuthorizationOptions) async throws -> Bool {
        false
    }

    func add(_ request: UNNotificationRequest) async throws {
        self.lock.withLock { self.requests.append(request) }
    }
}

/// Course store over a dictionary keyed by course id; one organisation.
actor StubCourseRepository: CourseRepository {
    private var courses: [String: Course]

    init(_ courses: [Course] = []) {
        self.courses = Dictionary(uniqueKeysWithValues: courses.map { ($0.id, $0) })
    }

    func upsert(_ course: Course) async throws {
        self.courses[course.id] = course
    }

    func upsertAll(_ courses: [Course]) async throws {
        for course in courses {
            self.courses[course.id] = course
        }
    }

    func find(id: String, orgId: String) async throws -> Course? {
        self.courses[id].flatMap { $0.orgId == orgId ? $0 : nil }
    }

    func all(forOrgId orgId: String) async throws -> [Course] {
        self.courses.values.filter { $0.orgId == orgId }.sorted { $0.title < $1.title }
    }

    func forSemester(_ semesterId: String, orgId: String) async throws -> [Course] {
        try await self.all(forOrgId: orgId).filter { $0.semesterId == semesterId }
    }

    func replaceAllForSemester(_: String, orgId _: String, with courses: [Course]) async throws {
        try await self.upsertAll(courses)
    }

    func updateColorGroup(_: Int, id _: String, orgId _: String) async throws {}

    func deleteAll(forOrgId orgId: String) async throws {
        self.courses = self.courses.filter { $0.value.orgId != orgId }
    }
}

/// Strings that show which form the dispatcher picked.
let markerNotificationStrings = NotificationStrings(
    activityTitle: { count in "title:\(count)" },
    activityBodySingleCourse: { course in "single:\(course)" },
    activityBodyFewCourses: { courses in "few:\(courses.joined(separator: "|"))" },
    activityBodyManyCourses: { count in "many:\(count)" },
    activityBodyWithoutCourse: "none",
    enrolmentTitle: { count in "place:\(count)" },
    enrolmentBodySingleCourse: { course in "placeSingle:\(course)" },
    enrolmentBodyManyCourses: { count in "placeMany:\(count)" }
)
