//
//  EnrolmentNotificationPoller.swift
//  StudIpPlatform / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The second half of a background refresh: did one of the open
//  enrolments come through? The person signed up on the Stud.IP web page
//  and is waiting on a list or a draw; the only thing
//  the JSON:API tells us is whether they are a member by now.
//
//  Once a day per row (``PendingEnrolmentPolicy/checkInterval``), with
//  one read of the person's own memberships covering all of them – the
//  same collection the course sync uses, so a run that follows the sync
//  usually answers from its cache.
//
//  Two deliberate differences to ``ActivityNotificationPoller``:
//    - The read happens even with notifications switched off. It ends the
//      tracking of a course the person has long been a member of; only
//      the notification is silenced, not the housekeeping.
//    - A failed read keeps `lastCheckedAt` where it is, so the next run
//      covers the gap instead of waiting another day.
//
//  A sign-out during the run writes nothing: the teardown has removed the
//  list already, and writing it back would resurrect the previous
//  account's courses.
//

import Foundation
import OSLog
import StudIpCore

/// Reads the memberships of one organisation's open enrolments and
/// announces the ones that came through.
public final class EnrolmentNotificationPoller: Sendable {
    /// What one poll did – logged, and asserted on in tests.
    public enum Outcome: Equatable, Sendable, CustomStringConvertible {
        /// No open enrolment is followed for the organisation.
        case nothingTracked
        /// Every followed row was read within the last day.
        case notDue
        /// The memberships could not be read; the rows stay due.
        case unavailable
        /// The memberships were read; none of the open enrolments came through.
        case nothingNew
        /// This many enrolments came through; one notification was attempted.
        case announced(Int)
        /// The account was signed out during the poll; nothing written.
        case signedOut

        /// Log form; carries counts only.
        public var description: String {
            switch self {
            case .nothingTracked: "nothingTracked"
            case .notDue: "notDue"
            case .unavailable: "unavailable"
            case .nothingNew: "nothingNew"
            case let .announced(count): "announced(\(count))"
            case .signedOut: "signedOut"
            }
        }
    }

    /// The course ids the person is a member of in that organisation;
    /// `nil` when the memberships could not be read.
    public typealias FetchEnrolledCourseIds = @Sendable (_ orgId: String) async -> Set<String>?

    private let fetchEnrolledCourseIds: FetchEnrolledCourseIds
    private let store: PendingEnrolmentStore
    private let dispatcher: NotificationDispatcher
    private let settings: BackgroundSyncSettings
    private let sessionEpoch: SessionEpoch
    private let now: @Sendable () -> Date

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "platform.sync.enrolments"
    )

    /// Creates the poller over a membership reader, the list of open
    /// enrolments and the notification dispatcher.
    public init(
        fetchEnrolledCourseIds: @escaping FetchEnrolledCourseIds,
        store: PendingEnrolmentStore,
        dispatcher: NotificationDispatcher,
        settings: BackgroundSyncSettings,
        sessionEpoch: SessionEpoch = .shared,
        now: @Sendable @escaping () -> Date = { Date() }
    ) {
        self.fetchEnrolledCourseIds = fetchEnrolledCourseIds
        self.store = store
        self.dispatcher = dispatcher
        self.settings = settings
        self.sessionEpoch = sessionEpoch
        self.now = now
    }

    /// Polls once for `orgId` on behalf of the session `epoch` belongs to.
    @discardableResult
    public func poll(orgId: String, epoch: SessionEpoch.Token) async -> Outcome {
        let list = self.store.load(forOrgId: orgId)
        guard list.isEmpty == false else { return .nothingTracked }

        let now = self.now()
        let due = PendingEnrolmentPolicy.due(in: list, now: now)
        guard due.isEmpty == false else { return .notDue }

        guard let enrolled = await self.fetchEnrolledCourseIds(orgId) else {
            Self.logger.info("Enrolment poll – memberships unavailable, rows stay due.")
            return self.sessionEpoch.isCurrent(epoch) ? .unavailable : .signedOut
        }
        let arrived = due.filter { enrolled.contains($0.courseId) }
        let stillWaiting = due.filter { enrolled.contains($0.courseId) == false }
        var signedOut = false
        self.store.update(forOrgId: orgId) { current in
            guard self.sessionEpoch.isCurrent(epoch) else {
                signedOut = true
                return nil
            }
            return Self.merging(arrived: arrived, checked: stillWaiting, checkedAt: now, into: current)
        }
        guard signedOut == false else { return .signedOut }

        guard arrived.isEmpty == false else { return .nothingNew }
        if self.settings.areNotificationsEnabled {
            let sessionEpoch = self.sessionEpoch
            await self.dispatcher.notifyAboutEnrolments(
                courseTitles: arrived.map(\.courseTitle),
                orgId: orgId
            ) {
                sessionEpoch.isCurrent(epoch)
            }
        }
        return .announced(arrived.count)
    }

    /// The stored list `current` with the outcome of one poll applied:
    /// `arrived` rows leave it, `checked` rows get `now` as their
    /// `lastCheckedAt`.
    ///
    /// Only rows still exactly as the poll read them are touched. A course
    /// followed while the poll was reading – new, or followed again with
    /// a fresh `startedAt` – stays as the follow wrote it, and a row
    /// removed in the meantime stays removed.
    static func merging(
        arrived: [PendingEnrolment],
        checked: [PendingEnrolment],
        checkedAt now: Date,
        into current: [PendingEnrolment]
    ) -> [PendingEnrolment] {
        let arrivedRows = Set(arrived.map(RowKey.init))
        let checkedRows = Set(checked.map(RowKey.init))
        return current.compactMap { enrolment in
            let key = RowKey(enrolment)
            if arrivedRows.contains(key) { return nil }
            guard checkedRows.contains(key) else { return enrolment }
            var marked = enrolment
            marked.lastCheckedAt = now
            return marked
        }
    }

    /// Identifies one follow of a course: the same course followed again
    /// is a different row.
    private struct RowKey: Hashable {
        let courseId: String
        let startedAt: Date

        init(_ enrolment: PendingEnrolment) {
            self.courseId = enrolment.courseId
            self.startedAt = enrolment.startedAt
        }
    }
}
