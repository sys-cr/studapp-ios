//
//  NotificationDispatcher.swift
//  StudIpPlatform / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The local notification after a background refresh found new activity
//  in the person's Stud.IP. **Privacy by design**:
//
//    - No titles or contents of what happened (a file name, a forum post
//      or a message subject can be sensitive – "Exam-Solution-2026.pdf").
//    - At most course names, because course names are public (every
//      Stud.IP user with a login sees the course catalogue).
//    - For many courses the body collapses into an aggregate form
//      ("In 4 courses") so the lock screen does not reveal a whole list.
//    - `userInfo` contains only the orgId + type marker, no tokens /
//      server details.
//
//  i18n strings are injected by the app target as a
//  ``NotificationStrings`` struct – the platform layer does not own
//  UI strings.
//

import Foundation
import OSLog
import StudIpCore
import UserNotifications

/// User-visible strings for the notifications. Resolved by the app
/// target against `Localizable.xcstrings` and passed in on init of
/// ``NotificationDispatcher``.
public struct NotificationStrings: Sendable {
    /// Title naming how many new activities there are
    /// (`count → "3 new updates"`), pluralised by the app target.
    public let activityTitle: @Sendable (Int) -> String

    /// Body when exactly one course is affected. `(courseTitle) → body`.
    public let activityBodySingleCourse: @Sendable (String) -> String

    /// Body when 2–3 courses are affected. `(courseTitleList) → body`.
    public let activityBodyFewCourses: @Sendable ([String]) -> String

    /// Body when more courses are affected, or not all of them are known
    /// locally. `(courseCount) → body`.
    public let activityBodyManyCourses: @Sendable (Int) -> String

    /// Body when no activity belongs to a course – a message, an
    /// institute or a system announcement.
    public let activityBodyWithoutCourse: String

    /// Title when an open enrolment came through
    /// (`count → "You got a place"`), pluralised by the app target.
    public let enrolmentTitle: @Sendable (Int) -> String

    /// Body naming the one course the person is now a member of.
    public let enrolmentBodySingleCourse: @Sendable (String) -> String

    /// Body when several enrolments came through at once.
    public let enrolmentBodyManyCourses: @Sendable (Int) -> String

    /// Creates the string set from the title formatters and the body forms.
    public init(
        activityTitle: @Sendable @escaping (Int) -> String,
        activityBodySingleCourse: @Sendable @escaping (String) -> String,
        activityBodyFewCourses: @Sendable @escaping ([String]) -> String,
        activityBodyManyCourses: @Sendable @escaping (Int) -> String,
        activityBodyWithoutCourse: String,
        enrolmentTitle: @Sendable @escaping (Int) -> String,
        enrolmentBodySingleCourse: @Sendable @escaping (String) -> String,
        enrolmentBodyManyCourses: @Sendable @escaping (Int) -> String
    ) {
        self.activityTitle = activityTitle
        self.activityBodySingleCourse = activityBodySingleCourse
        self.activityBodyFewCourses = activityBodyFewCourses
        self.activityBodyManyCourses = activityBodyManyCourses
        self.activityBodyWithoutCourse = activityBodyWithoutCourse
        self.enrolmentTitle = enrolmentTitle
        self.enrolmentBodySingleCourse = enrolmentBodySingleCourse
        self.enrolmentBodyManyCourses = enrolmentBodyManyCourses
    }
}

/// Bridge between the activity stream and `UNUserNotificationCenter`.
///
/// Lives as an `actor` so parallel sync runs trigger the permission
/// prompt only once (Apple idempotency) and the notification posts
/// run order-stable through the same center instance.
public actor NotificationDispatcher {
    // MARK: - Dependencies

    private let center: any UserNotificationCenterProtocol
    private let courseRepository: any CourseRepository
    private let strings: NotificationStrings
    private let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "platform.sync.notifications"
    )

    /// Thread of every activity notification; a later one groups with the
    /// earlier ones on the lock screen.
    static let activityThread = "de.studapp2.open.activity.new"

    /// Thread of the notifications about an enrolment that came through.
    /// Its own thread, so news about a place does not disappear into the
    /// stack of "what is new in your Stud.IP".
    static let enrolmentThread = "de.studapp2.open.enrolment.granted"

    // MARK: - Init

    /// Creates a dispatcher posting to `center` and resolving course titles from `courseRepository`.
    public init(
        center: any UserNotificationCenterProtocol = UNUserNotificationCenter.current(),
        courseRepository: any CourseRepository,
        strings: NotificationStrings
    ) {
        self.center = center
        self.courseRepository = courseRepository
        self.strings = strings
    }

    // MARK: - Permission

    /// If not yet decided, prompts the user for authorisation to post
    /// local notifications. Returns the current state (`true` =
    /// posting allowed). Idempotent: if permission has already been
    /// granted or denied, no second system dialog is shown.
    @discardableResult
    public func requestAuthorizationIfNeeded() async -> Bool {
        switch await self.center.authorizationStatus() {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            do {
                return try await self.center.requestAuthorization(
                    options: [.alert, .sound, .badge]
                )
            } catch {
                self.logger.error(
                    "Notification authorization failed – \(error.localizedDescription, privacy: .public)"
                )
                return false
            }
        @unknown default:
            return false
        }
    }

    /// Whether the system currently lets the app post. Never prompts.
    public func isAuthorized() async -> Bool {
        switch await self.center.authorizationStatus() {
        case .authorized, .provisional, .ephemeral:
            true
        default:
            false
        }
    }

    // MARK: - Post

    /// Posts one summary notification about `activities`. No-op for an
    /// empty list, without permission, or when `isStillCurrent` turns
    /// `false` while the course titles are looked up – the account was
    /// signed out and its news must not surface any more.
    ///
    /// Returns whether a notification was handed to the system.
    @discardableResult
    public func notifyAboutActivities(
        _ activities: [Activity],
        orgId: String,
        isStillCurrent: @Sendable () -> Bool = { true }
    ) async -> Bool {
        guard activities.isEmpty == false, await self.isAuthorized() else { return false }

        let courseIds = Self.courseIdsByRecency(activities)
        let courseTitles = await self.resolveCourseTitles(ids: courseIds, orgId: orgId)

        let content = UNMutableNotificationContent()
        content.title = self.strings.activityTitle(activities.count)
        content.body = self.makeBody(courseCount: courseIds.count, courseTitles: courseTitles)
        content.sound = .default
        content.userInfo = [
            "type": "activity.new",
            "orgId": orgId
        ]
        content.threadIdentifier = Self.activityThread

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil // immediate
        )
        guard isStillCurrent() else { return false }
        do {
            try await self.center.add(request)
            return true
        } catch {
            self.logger.error(
                "Notification add failed – \(error.localizedDescription, privacy: .public)"
            )
            return false
        }
    }

    /// Posts one notification about the open enrolments that came
    /// through. No-op for an empty list, without permission, or when
    /// `isStillCurrent` turns `false` – the account was signed out and
    /// its courses must not surface any more.
    ///
    /// Naming the course is sound here: the title is public, and a
    /// notification that withheld it ("A place came free") would send the
    /// person looking through Stud.IP for which one.
    ///
    /// Returns whether a notification was handed to the system.
    @discardableResult
    public func notifyAboutEnrolments(
        courseTitles: [String],
        orgId: String,
        isStillCurrent: @Sendable () -> Bool = { true }
    ) async -> Bool {
        guard courseTitles.isEmpty == false, await self.isAuthorized() else { return false }

        let content = UNMutableNotificationContent()
        content.title = self.strings.enrolmentTitle(courseTitles.count)
        content.body = courseTitles.count == 1
            ? self.strings.enrolmentBodySingleCourse(courseTitles[0])
            : self.strings.enrolmentBodyManyCourses(courseTitles.count)
        content.sound = .default
        content.userInfo = [
            "type": "enrolment.granted",
            "orgId": orgId
        ]
        content.threadIdentifier = Self.enrolmentThread

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil // immediate
        )
        guard isStillCurrent() else { return false }
        do {
            try await self.center.add(request)
            return true
        } catch {
            self.logger.error(
                "Enrolment notification add failed – \(error.localizedDescription, privacy: .public)"
            )
            return false
        }
    }

    // MARK: - Internals

    /// The distinct course ids of `activities`, the course of the newest
    /// activity first – the order the body names them in.
    static func courseIdsByRecency(_ activities: [Activity]) -> [String] {
        var seen: Set<String> = []
        return activities
            .sorted { $0.mkdate > $1.mkdate }
            .compactMap(\.courseId)
            .filter { seen.insert($0).inserted }
    }

    /// Resolves course IDs into readable titles, keeping their order.
    /// Courses missing from the local store (another semester, a course
    /// joined since the last foreground sync) are skipped; the body then
    /// falls back to the count.
    func resolveCourseTitles(
        ids: [String],
        orgId: String
    ) async -> [String] {
        var titles: [String] = []
        for id in ids {
            if let course = try? await courseRepository.find(id: id, orgId: orgId) {
                // Display-cleaned – same rule that the nav bars,
                // home widget and list rows apply.
                titles.append(course.displayTitle)
            }
        }
        return titles
    }

    /// Builds the body. Four cases:
    ///   1. No course involved:       "New in your Stud.IP"
    ///   2. Exactly one known course: "In “Algorithmik”"
    ///   3. Two or three, all known:  "In “Algorithmik”, “Logik”"
    ///   4. More, or not all known:   "In 4 courses"
    ///
    /// Privacy note: no titles of what happened, no user IDs.
    func makeBody(
        courseCount: Int,
        courseTitles: [String]
    ) -> String {
        guard courseCount > 0 else { return self.strings.activityBodyWithoutCourse }
        guard courseTitles.count == courseCount else {
            return self.strings.activityBodyManyCourses(courseCount)
        }
        switch courseCount {
        case 1:
            return self.strings.activityBodySingleCourse(courseTitles[0])
        case 2 ... 3:
            return self.strings.activityBodyFewCourses(courseTitles)
        default:
            return self.strings.activityBodyManyCourses(courseCount)
        }
    }
}

// MARK: - Test seam

/// Minimal protocol mirror of the `UNUserNotificationCenter` API that
/// ``NotificationDispatcher`` needs. Allows an in-memory fake in tests
/// without mocking `UNUserNotificationCenter.current()` – and asks for
/// the authorisation status rather than `UNNotificationSettings`, which a
/// test cannot build.
public protocol UserNotificationCenterProtocol: AnyObject, Sendable {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
}

// `UNUserNotificationCenter` is documented thread-safe but not annotated `Sendable`.
extension UNUserNotificationCenter: @retroactive @unchecked Sendable {}
extension UNUserNotificationCenter: UserNotificationCenterProtocol {
    /// The current authorisation status from the system settings.
    public func authorizationStatus() async -> UNAuthorizationStatus {
        await self.notificationSettings().authorizationStatus
    }
}
