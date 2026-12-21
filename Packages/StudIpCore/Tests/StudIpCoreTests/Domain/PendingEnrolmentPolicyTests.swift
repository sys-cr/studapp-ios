//
//  PendingEnrolmentPolicyTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The rules of the open-enrolment list: the limit of ten, the daily
//  interval and what a second sign-up does.
//

import Foundation
@testable import StudIpCore
import XCTest

final class PendingEnrolmentPolicyTests: StudIpTestCase {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func enrolment(
        _ courseId: String,
        startedAt: Date = PendingEnrolmentPolicyTests.now,
        lastCheckedAt: Date? = nil
    ) -> PendingEnrolment {
        PendingEnrolment(
            courseId: courseId,
            courseTitle: "Course \(courseId)",
            startedAt: startedAt,
            lastCheckedAt: lastCheckedAt
        )
    }

    // MARK: - adding

    func test_adding_keepsTheNewestFirst() {
        let older = self.enrolment("a", startedAt: Self.now.addingTimeInterval(-60))
        let newer = self.enrolment("b")

        let list = PendingEnrolmentPolicy.adding(newer, to: [older])

        XCTAssertEqual(list.map(\.courseId), ["b", "a"])
    }

    func test_adding_dropsTheOldestBeyondTheLimit() {
        let existing = (0 ..< PendingEnrolmentPolicy.limit).map { index in
            self.enrolment("old-\(index)", startedAt: Self.now.addingTimeInterval(Double(-index - 1)))
        }

        let list = PendingEnrolmentPolicy.adding(self.enrolment("new"), to: existing)

        XCTAssertEqual(list.count, PendingEnrolmentPolicy.limit)
        XCTAssertEqual(list.first?.courseId, "new")
        XCTAssertFalse(list.contains { $0.courseId == "old-9" })
    }

    func test_adding_theSameCourseTwice_renewsTheRowInsteadOfDoublingIt() {
        let first = self.enrolment("a", startedAt: Self.now.addingTimeInterval(-3_600), lastCheckedAt: Self.now)
        let again = self.enrolment("a")

        let list = PendingEnrolmentPolicy.adding(again, to: [first])

        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.startedAt, Self.now)
        XCTAssertNil(list.first?.lastCheckedAt)
    }

    // MARK: - due

    func test_due_takesRowsNeverRead() {
        let list = [self.enrolment("a")]

        XCTAssertEqual(PendingEnrolmentPolicy.due(in: list, now: Self.now).map(\.courseId), ["a"])
    }

    func test_due_skipsRowsReadWithinTheDay() {
        let list = [self.enrolment("a", lastCheckedAt: Self.now.addingTimeInterval(-3_600))]

        XCTAssertTrue(PendingEnrolmentPolicy.due(in: list, now: Self.now).isEmpty)
    }

    func test_due_takesRowsReadLongerAgoThanTheInterval() {
        let checked = Self.now.addingTimeInterval(-PendingEnrolmentPolicy.checkInterval)
        let list = [self.enrolment("a", lastCheckedAt: checked)]

        XCTAssertEqual(PendingEnrolmentPolicy.due(in: list, now: Self.now).map(\.courseId), ["a"])
    }

    func test_due_takesRowsStampedInTheFuture() {
        // Clock set back: a stamp ahead of now would otherwise park the
        // row until the clock catches up.
        let list = [self.enrolment("a", lastCheckedAt: Self.now.addingTimeInterval(7 * 24 * 3_600))]

        XCTAssertEqual(PendingEnrolmentPolicy.due(in: list, now: Self.now).map(\.courseId), ["a"])
    }

    // MARK: - removing and marking

    func test_removing_dropsOnlyTheNamedCourses() {
        let list = [self.enrolment("a"), self.enrolment("b"), self.enrolment("c")]

        let remaining = PendingEnrolmentPolicy.removing(courseIds: ["a", "c"], from: list)

        XCTAssertEqual(remaining.map(\.courseId), ["b"])
    }

    func test_marking_stampsOnlyTheNamedCourses() {
        let list = [self.enrolment("a"), self.enrolment("b")]

        let marked = PendingEnrolmentPolicy.marking(courseIds: ["a"], checkedAt: Self.now, in: list)

        XCTAssertEqual(marked.first { $0.courseId == "a" }?.lastCheckedAt, Self.now)
        XCTAssertNil(marked.first { $0.courseId == "b" }?.lastCheckedAt)
    }
}
