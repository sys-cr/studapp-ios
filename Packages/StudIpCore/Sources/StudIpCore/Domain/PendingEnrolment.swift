//
//  PendingEnrolment.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A course the person signed up for on the Stud.IP web page and is
//  still waiting on: a place on a waiting list, a draw, an admission
//  the lecturer has to confirm.
//
//  The JSON:API carries no enrolment state – no waiting-list position,
//  no draw result. What it does carry is the one
//  fact that matters in the end: whether the person is a member of the
//  course. So the list holds only what is still open, and a row leaves
//  it as soon as the membership appears. There is no status field,
//  because every row in the list has the same status.
//
//  Kept small on purpose: a course id, its public title for the
//  notification, when the person started, and when the background
//  refresh last looked. Nothing about the admission procedure, which
//  stays in Stud.IP.
//

import Foundation

/// One course whose enrolment is still open.
public struct PendingEnrolment: Codable, Equatable, Sendable, Identifiable {
    /// Stud.IP id of the course.
    public let courseId: String

    /// Display title at the time of signing up. Course titles are public
    /// – every person with a Stud.IP login reads the course catalogue –
    /// so the notification may name it.
    public let courseTitle: String

    /// When the person left for the Stud.IP web page. Decides which row
    /// drops out once the list is full.
    public let startedAt: Date

    /// When the background refresh last read the membership, `nil` before
    /// the first look.
    public var lastCheckedAt: Date?

    /// The course id – one row per course.
    public var id: String {
        self.courseId
    }

    /// Creates a row for a course the person just signed up for.
    public init(
        courseId: String,
        courseTitle: String,
        startedAt: Date,
        lastCheckedAt: Date? = nil
    ) {
        self.courseId = courseId
        self.courseTitle = courseTitle
        self.startedAt = startedAt
        self.lastCheckedAt = lastCheckedAt
    }
}

/// The rules the list of open enrolments follows. Pure, so the limit and
/// the interval can be tested without a server or a clock.
public enum PendingEnrolmentPolicy {
    /// How many open enrolments are followed per person. Beyond that the
    /// oldest drops out: the list costs one membership read
    /// per background run, and someone who signed up for a dozen courses
    /// months ago is not waiting on them any more.
    public static let limit = 10

    /// How often one row is read at most. A draw or a waiting list moves
    /// in days, not minutes, and the background refresh runs every half
    /// hour.
    public static let checkInterval: TimeInterval = 24 * 60 * 60

    /// Puts `enrolment` at the front of `list`, newest first, and cuts
    /// the list to ``limit``.
    ///
    /// A course already in the list is replaced, so signing up a second
    /// time renews the row instead of adding one and keeps it from
    /// dropping out ahead of its time.
    public static func adding(
        _ enrolment: PendingEnrolment,
        to list: [PendingEnrolment]
    ) -> [PendingEnrolment] {
        let others = list.filter { $0.courseId != enrolment.courseId }
        return ([enrolment] + others)
            .sorted { $0.startedAt > $1.startedAt }
            .prefix(self.limit)
            .map { $0 }
    }

    /// `list` without the given courses – the membership arrived, or the
    /// person is no longer waiting.
    public static func removing(
        courseIds: Set<String>,
        from list: [PendingEnrolment]
    ) -> [PendingEnrolment] {
        list.filter { courseIds.contains($0.courseId) == false }
    }

    /// The rows that may be read again at `now`: never read, or read
    /// longer ago than ``checkInterval``.
    ///
    /// A `lastCheckedAt` in the future means the clock was set back; the
    /// row counts as due, which costs one read and cannot miss a place.
    public static func due(in list: [PendingEnrolment], now: Date) -> [PendingEnrolment] {
        list.filter { enrolment in
            guard let checked = enrolment.lastCheckedAt else { return true }
            guard checked <= now else { return true }
            return now.timeIntervalSince(checked) >= self.checkInterval
        }
    }

    /// `list` with `now` written into the rows that were just read.
    public static func marking(
        courseIds: Set<String>,
        checkedAt now: Date,
        in list: [PendingEnrolment]
    ) -> [PendingEnrolment] {
        list.map { enrolment in
            guard courseIds.contains(enrolment.courseId) else { return enrolment }
            var marked = enrolment
            marked.lastCheckedAt = now
            return marked
        }
    }
}
