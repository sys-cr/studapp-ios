//
//  PendingEnrolmentStore.swift
//  StudIpPlatform / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Where the open enrolments of one organisation are kept between two
//  background runs.
//
//  `UserDefaults`, like the activity-stream baseline next door: a list of
//  at most ten course ids is not worth a Core Data entity, and the
//  background task has to read it before the store stack is up. It is
//  account data, not a preference, so the key carries the org id and the
//  sign-out removes it with the other per-tenant keys (`DeviceTraces`).
//
//  Nothing here is secret – a course id and its public title – so the
//  Keychain would buy nothing. The file is excluded from the backup by
//  the same rule as the rest of the app's defaults.
//

import Foundation
import OSLog
import StudIpCore

/// Reads and writes one organisation's open enrolments.
///
/// Every change runs as one read-modify-write under a lock
/// (``update(forOrgId:_:)``), so a follow from the course page and the
/// background poller writing its result cannot overwrite each other.
///
/// `@unchecked Sendable`: the stored properties are a `UserDefaults`,
/// which is thread-safe but not annotated `Sendable`, and an immutable
/// clock closure.
public final class PendingEnrolmentStore: @unchecked Sendable {
    /// Prefix of the per-organisation key; the org id follows it.
    public static let keyPrefix = "feat.courses.pending_enrolments.v1."

    /// Serialises the read-modify-write cycles. Shared by every instance,
    /// because two stores on the same defaults write the same keys.
    private static let lock = NSLock()

    private let defaults: UserDefaults
    private let now: @Sendable () -> Date

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "platform.sync.enrolments"
    )

    /// Creates the store on the given defaults.
    public init(
        defaults: UserDefaults = .standard,
        now: @Sendable @escaping () -> Date = { Date() }
    ) {
        self.defaults = defaults
        self.now = now
    }

    /// The organisation's open enrolments, newest first; empty when none
    /// are followed or the stored list cannot be read any more.
    public func load(forOrgId orgId: String) -> [PendingEnrolment] {
        guard let data = self.defaults.data(forKey: Self.key(orgId)) else { return [] }
        do {
            return try JSONDecoder().decode([PendingEnrolment].self, from: data)
        } catch {
            // A list this app can no longer read is a list it must not
            // act on; dropping it costs the person a notification, not a
            // place in a course.
            Self.logger.error("Pending enrolments unreadable – list dropped.")
            self.defaults.removeObject(forKey: Self.key(orgId))
            return []
        }
    }

    /// Replaces the organisation's list; an empty list removes the key.
    public func save(_ enrolments: [PendingEnrolment], forOrgId orgId: String) {
        guard enrolments.isEmpty == false else {
            self.defaults.removeObject(forKey: Self.key(orgId))
            return
        }
        do {
            let data = try JSONEncoder().encode(enrolments)
            self.defaults.set(data, forKey: Self.key(orgId))
        } catch {
            Self.logger.error("Pending enrolments could not be written.")
        }
    }

    /// Reads the organisation's list, hands it to `transform` and writes
    /// the result back, with no other change of this store in between.
    /// `transform` returns `nil` to leave the stored list as it is.
    ///
    /// `transform` runs under the lock: it must not call back into the
    /// store.
    public func update(
        forOrgId orgId: String,
        _ transform: ([PendingEnrolment]) -> [PendingEnrolment]?
    ) {
        Self.lock.withLock {
            guard let list = transform(self.load(forOrgId: orgId)) else { return }
            self.save(list, forOrgId: orgId)
        }
    }

    /// Follows the course from now on, within the limit of
    /// `PendingEnrolmentPolicy/limit`.
    public func add(courseId: String, courseTitle: String, forOrgId orgId: String) {
        let enrolment = PendingEnrolment(
            courseId: courseId,
            courseTitle: courseTitle,
            startedAt: self.now()
        )
        self.update(forOrgId: orgId) { list in
            PendingEnrolmentPolicy.adding(enrolment, to: list)
        }
    }

    /// Stops following the course – the membership arrived, or the person
    /// withdrew in Stud.IP.
    public func remove(courseId: String, forOrgId orgId: String) {
        self.update(forOrgId: orgId) { list in
            PendingEnrolmentPolicy.removing(courseIds: [courseId], from: list)
        }
    }

    /// Whether the course is currently followed.
    public func isFollowing(courseId: String, forOrgId orgId: String) -> Bool {
        self.load(forOrgId: orgId).contains { $0.courseId == courseId }
    }

    private static func key(_ orgId: String) -> String {
        self.keyPrefix + orgId
    }
}
