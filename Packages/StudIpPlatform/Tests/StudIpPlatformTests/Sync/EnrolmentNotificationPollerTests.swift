//
//  EnrolmentNotificationPollerTests.swift
//  StudIpPlatformTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  One background look at the open enrolments: a place that came through
//  becomes a notification and ends the following, a row read today is
//  left alone, a failed read keeps the row due, and a sign-out writes
//  nothing back.
//

import StudIpCore
@testable import StudIpPlatform
import UserNotifications
import XCTest

final class EnrolmentNotificationPollerTests: XCTestCase {
    private static let orgId = "org"
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var defaults: UserDefaults!
    private var suiteName: String!
    private var settings: BackgroundSyncSettings!
    private var store: PendingEnrolmentStore!
    private var center: FakeNotificationCenter!
    private var epoch: SessionEpoch!

    override func setUp() {
        super.setUp()
        self.suiteName = "test.de.studapp2.open.enrolment-poller.\(UUID().uuidString)"
        self.defaults = UserDefaults(suiteName: self.suiteName)
        self.settings = BackgroundSyncSettings(defaults: self.defaults)
        self.settings.areNotificationsEnabled = true
        self.store = PendingEnrolmentStore(defaults: self.defaults, now: { Self.now })
        self.center = FakeNotificationCenter()
        self.epoch = SessionEpoch()
    }

    override func tearDown() {
        self.defaults.removePersistentDomain(forName: self.suiteName)
        self.defaults = nil
        super.tearDown()
    }

    // MARK: - Nothing to do

    func test_nothingFollowed_readsNothing() async {
        let memberships = MembershipSpy(answer: ["course"])

        let outcome = await self.poller(memberships).poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .nothingTracked)
        let calls = await memberships.calls
        XCTAssertTrue(calls.isEmpty)
    }

    func test_everyRowReadToday_readsNothing() async {
        self.store.save(
            [self.enrolment("course", lastCheckedAt: Self.now.addingTimeInterval(-3_600))],
            forOrgId: Self.orgId
        )
        let memberships = MembershipSpy(answer: ["course"])

        let outcome = await self.poller(memberships).poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .notDue)
        let calls = await memberships.calls
        XCTAssertTrue(calls.isEmpty, "the daily interval holds the read back")
    }

    // MARK: - A place came through

    func test_membershipArrived_announcesIt_andStopsFollowing() async {
        self.store.save([self.enrolment("course", title: "Algorithmik")], forOrgId: Self.orgId)

        let outcome = await self.poller(MembershipSpy(answer: ["course", "other"]))
            .poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .announced(1))
        XCTAssertEqual(self.center.posted.count, 1)
        XCTAssertEqual(self.center.posted.first?.content.body, "placeSingle:Algorithmik")
        XCTAssertTrue(self.store.load(forOrgId: Self.orgId).isEmpty, "a member is no longer waiting")
    }

    func test_severalAtOnce_areOneNotification() async {
        self.store.save(
            [self.enrolment("a"), self.enrolment("b")],
            forOrgId: Self.orgId
        )

        let outcome = await self.poller(MembershipSpy(answer: ["a", "b"]))
            .poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .announced(2))
        XCTAssertEqual(self.center.posted.count, 1)
        XCTAssertEqual(self.center.posted.first?.content.body, "placeMany:2")
    }

    func test_stillWaiting_postsNothing_andStampsTheRow() async {
        self.store.save([self.enrolment("course")], forOrgId: Self.orgId)

        let outcome = await self.poller(MembershipSpy(answer: ["other"]))
            .poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .nothingNew)
        XCTAssertTrue(self.center.posted.isEmpty)
        XCTAssertEqual(self.store.load(forOrgId: Self.orgId).first?.lastCheckedAt, Self.now)
    }

    // MARK: - Muted, failed, signed out

    func test_notificationsSwitchedOff_stillEndsTheFollowing() async {
        // The read is housekeeping as much as news: a course the person
        // has long been a member of must leave the list either way.
        self.settings.areNotificationsEnabled = false
        self.store.save([self.enrolment("course")], forOrgId: Self.orgId)

        let outcome = await self.poller(MembershipSpy(answer: ["course"]))
            .poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .announced(1))
        XCTAssertTrue(self.center.posted.isEmpty, "nothing is posted while they are switched off")
        XCTAssertTrue(self.store.load(forOrgId: Self.orgId).isEmpty)
    }

    func test_failedRead_keepsTheRowDue() async {
        self.store.save([self.enrolment("course")], forOrgId: Self.orgId)

        let outcome = await self.poller(MembershipSpy(answer: nil))
            .poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .unavailable)
        XCTAssertNil(
            self.store.load(forOrgId: Self.orgId).first?.lastCheckedAt,
            "an unread row stays due instead of waiting another day"
        )
    }

    func test_signedOutWhileReading_postsNothing_andWritesNothing() async throws {
        self.store.save([self.enrolment("course")], forOrgId: Self.orgId)
        let epoch = try XCTUnwrap(self.epoch)
        let store = try XCTUnwrap(self.store)
        let memberships = MembershipSpy(answer: ["course"]) {
            // The teardown advances the epoch and clears the list.
            _ = epoch.advance()
            store.save([], forOrgId: Self.orgId)
        }
        let token = epoch.current

        let outcome = await self.poller(memberships).poll(orgId: Self.orgId, epoch: token)

        XCTAssertEqual(outcome, .signedOut)
        XCTAssertTrue(self.center.posted.isEmpty)
        XCTAssertTrue(
            self.store.load(forOrgId: Self.orgId).isEmpty,
            "no list of the previous account is written back"
        )
    }

    // MARK: - Follows during a poll

    func test_followDuringThePoll_survivesTheWrite() async throws {
        self.store.save([self.enrolment("course")], forOrgId: Self.orgId)
        let store = try XCTUnwrap(self.store)
        let memberships = MembershipSpy(answer: ["course"]) {
            // The person follows another course while the read is in flight.
            store.add(courseId: "new", courseTitle: "Neu", forOrgId: Self.orgId)
        }

        let outcome = await self.poller(memberships).poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .announced(1))
        let list = self.store.load(forOrgId: Self.orgId)
        XCTAssertEqual(list.map(\.courseId), ["new"], "the poll removes what arrived and keeps the new follow")
        XCTAssertNil(list.first?.lastCheckedAt, "the new follow was not part of the read")
    }

    func test_followAgainDuringThePoll_keepsTheRenewedRow() async throws {
        let later = Self.now.addingTimeInterval(60)
        self.store.save([self.enrolment("course")], forOrgId: Self.orgId)
        let renewing = PendingEnrolmentStore(defaults: self.defaults, now: { later })
        let memberships = MembershipSpy(answer: ["other"]) {
            renewing.add(courseId: "course", courseTitle: "Course course", forOrgId: Self.orgId)
        }

        let outcome = await self.poller(memberships).poll(orgId: Self.orgId, epoch: self.epoch.current)

        XCTAssertEqual(outcome, .nothingNew)
        let row = try XCTUnwrap(self.store.load(forOrgId: Self.orgId).first)
        XCTAssertEqual(row.startedAt, later)
        XCTAssertNil(row.lastCheckedAt, "a renewed follow is not stamped with the older read")
    }

    func test_unfollowDuringThePoll_staysRemoved() async throws {
        self.store.save([self.enrolment("course"), self.enrolment("other")], forOrgId: Self.orgId)
        let store = try XCTUnwrap(self.store)
        let memberships = MembershipSpy(answer: []) {
            store.remove(courseId: "course", forOrgId: Self.orgId)
        }

        _ = await self.poller(memberships).poll(orgId: Self.orgId, epoch: self.epoch.current)

        let list = self.store.load(forOrgId: Self.orgId)
        XCTAssertEqual(list.map(\.courseId), ["other"])
        XCTAssertEqual(list.first?.lastCheckedAt, Self.now)
    }

    // MARK: - Helpers

    private func enrolment(
        _ courseId: String,
        title: String? = nil,
        lastCheckedAt: Date? = nil
    ) -> PendingEnrolment {
        PendingEnrolment(
            courseId: courseId,
            courseTitle: title ?? "Course \(courseId)",
            startedAt: Self.now.addingTimeInterval(-7 * 24 * 3_600),
            lastCheckedAt: lastCheckedAt
        )
    }

    private func poller(_ memberships: MembershipSpy) -> EnrolmentNotificationPoller {
        EnrolmentNotificationPoller(
            fetchEnrolledCourseIds: { orgId in await memberships.read(orgId: orgId) },
            store: self.store,
            dispatcher: NotificationDispatcher(
                center: self.center,
                courseRepository: StubCourseRepository(),
                strings: markerNotificationStrings
            ),
            settings: self.settings,
            sessionEpoch: self.epoch,
            now: { Self.now }
        )
    }
}

/// Answers every membership read with the same result and records the calls.
private actor MembershipSpy {
    private let answer: Set<String>?
    private let onRead: @Sendable () -> Void
    private(set) var calls: [String] = []

    init(answer: Set<String>?, onRead: @escaping @Sendable () -> Void = {}) {
        self.answer = answer
        self.onRead = onRead
    }

    func read(orgId: String) -> Set<String>? {
        self.calls.append(orgId)
        self.onRead()
        return self.answer
    }
}
