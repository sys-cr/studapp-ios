//
//  ActivityNotificationPollerTests.swift
//  StudIpPlatformTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  One background poll of the activity stream: the first run only sets a
//  baseline, a delta becomes one notification, and every way of not
//  announcing – nothing new, no permission, a failed read, a sign-out –
//  leaves the baseline where the next run needs it.
//

import StudIpCore
@testable import StudIpPlatform
import UserNotifications
import XCTest

final class ActivityNotificationPollerTests: XCTestCase {
    private static let orgId = "org"
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let lastPoll = now.addingTimeInterval(-1_800)

    private var defaults: UserDefaults!
    private var suiteName: String!
    private var settings: BackgroundSyncSettings!
    private var center: FakeNotificationCenter!
    private var epoch: SessionEpoch!

    override func setUp() {
        super.setUp()
        self.suiteName = "test.de.studapp2.open.activity-poller.\(UUID().uuidString)"
        self.defaults = UserDefaults(suiteName: self.suiteName)
        self.settings = BackgroundSyncSettings(defaults: self.defaults)
        self.settings.areNotificationsEnabled = true
        self.center = FakeNotificationCenter()
        self.epoch = SessionEpoch()
    }

    override func tearDown() {
        self.defaults.removePersistentDomain(forName: self.suiteName)
        self.defaults = nil
        super.tearDown()
    }

    // MARK: - Baseline

    func test_firstRun_onlySetsTheBaseline() async {
        let stream = StreamSpy(answer: [Self.activity("1", course: "c-1")])

        let outcome = await self.poller(stream).poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .baselineSet)
        XCTAssertEqual(self.settings.lastActivityPoll(forOrgId: Self.orgId), Self.now)
        let calls = await stream.calls
        XCTAssertTrue(calls.isEmpty, "the backlog is never read")
        XCTAssertTrue(self.center.posted.isEmpty)
    }

    func test_baselineInTheFuture_startsOver() async {
        self.settings.setLastActivityPoll(Self.now.addingTimeInterval(3_600), forOrgId: Self.orgId)
        let stream = StreamSpy(answer: [Self.activity("1", course: nil)])

        let outcome = await self.poller(stream).poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .baselineSet)
        XCTAssertEqual(self.settings.lastActivityPoll(forOrgId: Self.orgId), Self.now)
        XCTAssertTrue(self.center.posted.isEmpty)
    }

    func test_baselineIsPerOrganisation() async {
        self.settings.setLastActivityPoll(Self.lastPoll, forOrgId: "other-org")
        let outcome = await self.poller(StreamSpy(answer: [])).poll(orgId: Self.orgId, epoch: self.epoch.current)
        XCTAssertEqual(outcome, .baselineSet)
        XCTAssertEqual(self.settings.lastActivityPoll(forOrgId: "other-org"), Self.lastPoll)
    }

    // MARK: - Delta

    func test_delta_postsOneNotification_withCourseNames_andMovesTheBaseline() async throws {
        self.settings.setLastActivityPoll(Self.lastPoll, forOrgId: Self.orgId)
        let stream = StreamSpy(answer: [
            Self.activity("1", course: "c-1"),
            Self.activity("2", course: "c-1"),
            Self.activity("3", course: nil)
        ])
        let courses = StubCourseRepository([Course(id: "c-1", orgId: Self.orgId, title: "Analysis")])

        let outcome = await self.poller(stream, courses: courses).poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .announced(3))
        XCTAssertEqual(self.center.posted.count, 1)
        let content = try XCTUnwrap(self.center.posted.first?.content)
        XCTAssertEqual(content.title, "title:3")
        XCTAssertEqual(content.body, "single:Analysis")
        XCTAssertEqual(self.settings.lastActivityPoll(forOrgId: Self.orgId), Self.now)
    }

    /// Both ends of the server's window are inclusive: the next window has
    /// to start one second after the previous end, or an activity in that
    /// very second is announced twice.
    func test_window_startsAfterThePreviousEnd_andEndsNow() async throws {
        self.settings.setLastActivityPoll(Self.lastPoll, forOrgId: Self.orgId)
        let stream = StreamSpy(answer: [])

        await self.poller(stream).poll(orgId: Self.orgId, epoch: self.epoch.current)

        let calls = await stream.calls
        let call = try XCTUnwrap(calls.first)
        XCTAssertEqual(call.orgId, Self.orgId)
        XCTAssertEqual(call.start, Self.lastPoll.addingTimeInterval(1))
        XCTAssertEqual(call.end, Self.now)
    }

    func test_window_looksBackAtMostAWeek() async throws {
        self.settings.setLastActivityPoll(Self.now.addingTimeInterval(-60 * 24 * 3_600), forOrgId: Self.orgId)
        let stream = StreamSpy(answer: [])

        await self.poller(stream).poll(orgId: Self.orgId, epoch: self.epoch.current)

        let calls = await stream.calls
        let call = try XCTUnwrap(calls.first)
        XCTAssertEqual(call.start, Self.now.addingTimeInterval(-ActivityNotificationPoller.maxLookBack))
    }

    func test_emptyDelta_postsNothing_andMovesTheBaseline() async {
        self.settings.setLastActivityPoll(Self.lastPoll, forOrgId: Self.orgId)

        let outcome = await self.poller(StreamSpy(answer: [])).poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .nothingNew)
        XCTAssertTrue(self.center.posted.isEmpty)
        XCTAssertEqual(self.settings.lastActivityPoll(forOrgId: Self.orgId), Self.now)
    }

    // MARK: - Not announcing

    func test_unreadableStream_postsNothing_andKeepsTheBaseline() async {
        self.settings.setLastActivityPoll(Self.lastPoll, forOrgId: Self.orgId)

        let outcome = await self.poller(StreamSpy(answer: nil)).poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .unavailable)
        XCTAssertTrue(self.center.posted.isEmpty)
        XCTAssertEqual(self.settings.lastActivityPoll(forOrgId: Self.orgId), Self.lastPoll)
    }

    func test_permissionDenied_readsNothing_postsNothing_andMovesTheBaseline() async {
        self.settings.setLastActivityPoll(Self.lastPoll, forOrgId: Self.orgId)
        self.center.setStatus(.denied)
        let stream = StreamSpy(answer: [Self.activity("1", course: nil)])

        let outcome = await self.poller(stream).poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .muted)
        let calls = await stream.calls
        XCTAssertTrue(calls.isEmpty)
        XCTAssertTrue(self.center.posted.isEmpty)
        XCTAssertEqual(
            self.settings.lastActivityPoll(forOrgId: Self.orgId), Self.now,
            "granting the permission later must not announce what happened while it was missing"
        )
    }

    func test_notificationsSwitchedOffInTheApp_readsNothing_postsNothing() async {
        self.settings.setLastActivityPoll(Self.lastPoll, forOrgId: Self.orgId)
        self.settings.areNotificationsEnabled = false
        let stream = StreamSpy(answer: [Self.activity("1", course: nil)])

        let outcome = await self.poller(stream).poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .muted)
        let calls = await stream.calls
        XCTAssertTrue(calls.isEmpty)
        XCTAssertTrue(self.center.posted.isEmpty)
    }

    func test_signedOutWhileReading_postsNothing_andWritesNothing() async throws {
        self.settings.setLastActivityPoll(Self.lastPoll, forOrgId: Self.orgId)
        let epoch = try XCTUnwrap(self.epoch)
        let stream = StreamSpy(answer: [Self.activity("1", course: nil)]) {
            // The teardown advances the epoch and removes the baseline.
            _ = epoch.advance()
        }
        let token = epoch.current
        let settings = try XCTUnwrap(self.settings)
        let poller = self.poller(stream) { settings.setLastActivityPoll(nil, forOrgId: Self.orgId) }

        let outcome = await poller.poll(orgId: Self.orgId, epoch: token)

        XCTAssertEqual(outcome, .signedOut)
        XCTAssertTrue(self.center.posted.isEmpty)
        XCTAssertNil(self.settings.lastActivityPoll(forOrgId: Self.orgId), "no baseline outlives the sign-out")
    }

    func test_signedOutBeforeTheFirstRun_setsNoBaseline() async {
        let token = self.epoch.current
        _ = self.epoch.advance()

        let outcome = await self.poller(StreamSpy(answer: [])).poll(orgId: Self.orgId, epoch: token)

        XCTAssertEqual(outcome, .signedOut)
        XCTAssertNil(self.settings.lastActivityPoll(forOrgId: Self.orgId))
    }

    // MARK: - Helpers

    private static func activity(_ id: String, course: String?) -> Activity {
        Activity(id: id, courseId: course, activityType: "documents", mkdate: self.lastPoll.addingTimeInterval(60))
    }

    /// `afterFetch` runs once the stream answered, before the poller goes on.
    private func poller(
        _ stream: StreamSpy,
        courses: any CourseRepository = StubCourseRepository(),
        afterFetch: @escaping @Sendable () -> Void = {}
    ) -> ActivityNotificationPoller {
        ActivityNotificationPoller(
            fetch: { orgId, start, end in
                let answer = await stream.read(orgId: orgId, start: start, end: end)
                afterFetch()
                return answer
            },
            dispatcher: NotificationDispatcher(
                center: self.center,
                courseRepository: courses,
                strings: markerNotificationStrings
            ),
            settings: self.settings,
            sessionEpoch: self.epoch,
            now: { Self.now }
        )
    }
}

/// Answers every stream read with the same result and records the windows.
private actor StreamSpy {
    struct Call {
        let orgId: String
        let start: Date
        let end: Date
    }

    private let answer: [Activity]?
    private let onRead: @Sendable () -> Void
    private(set) var calls: [Call] = []

    init(answer: [Activity]?, onRead: @escaping @Sendable () -> Void = {}) {
        self.answer = answer
        self.onRead = onRead
    }

    func read(orgId: String, start: Date, end: Date) -> [Activity]? {
        self.calls.append(Call(orgId: orgId, start: start, end: end))
        self.onRead()
        return self.answer
    }
}
