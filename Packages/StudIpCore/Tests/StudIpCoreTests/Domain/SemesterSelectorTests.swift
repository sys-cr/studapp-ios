//
//  SemesterSelectorTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Locks down the default-selection rule for semester pickers
//  (catalogue / files / schedule).
//

@testable import StudIpCore
import XCTest

final class SemesterSelectorTests: StudIpTestCase {
    // MARK: - Fixture helpers

    private static let cal = Calendar(identifier: .gregorian)
    private static let now = ISO8601DateFormatter().date(from: "2026-05-24T12:00:00Z")!

    private static func semester(
        id: String,
        startDaysFromNow: Int,
        endDaysFromNow: Int,
        visible: Bool = true,
        isCurrent: Bool = false
    ) -> Semester {
        let start = self.cal.date(byAdding: .day, value: startDaysFromNow, to: self.now)!
        let end = self.cal.date(byAdding: .day, value: endDaysFromNow, to: self.now)!
        return Semester(
            id: id,
            orgId: "dev",
            title: "Semester-\(id)",
            start: start,
            end: end,
            startOfLectures: start,
            endOfLectures: end,
            visible: visible,
            isCurrent: isCurrent
        )
    }

    // MARK: - Priority 1: earliest upcoming visible semester

    func test_default_picksEarliestUpcomingVisibleSemester() {
        let semesters = [
            Self.semester(id: "past", startDaysFromNow: -180, endDaysFromNow: -10),
            Self.semester(id: "next-fall", startDaysFromNow: 120, endDaysFromNow: 300),
            Self.semester(id: "next-spring", startDaysFromNow: 30, endDaysFromNow: 90),
            Self.semester(id: "current", startDaysFromNow: -50, endDaysFromNow: 20, isCurrent: true)
        ]
        let result = SemesterSelector.defaultSemester(in: semesters, now: Self.now)
        XCTAssertEqual(result?.id, "next-spring", "earliest upcoming wins over `isCurrent`")
    }

    func test_default_ignoresHiddenSemestersWhenChoosingUpcoming() {
        let semesters = [
            Self.semester(id: "hidden-upcoming", startDaysFromNow: 10, endDaysFromNow: 90, visible: false),
            Self.semester(id: "visible-upcoming", startDaysFromNow: 40, endDaysFromNow: 120)
        ]
        let result = SemesterSelector.defaultSemester(in: semesters, now: Self.now)
        XCTAssertEqual(result?.id, "visible-upcoming")
    }

    // MARK: - Priority 2: server-flagged current semester

    func test_default_fallsBackToCurrentWhenNoUpcomingExists() {
        let semesters = [
            Self.semester(id: "past", startDaysFromNow: -200, endDaysFromNow: -100),
            Self.semester(id: "now", startDaysFromNow: -50, endDaysFromNow: 20, isCurrent: true)
        ]
        let result = SemesterSelector.defaultSemester(in: semesters, now: Self.now)
        XCTAssertEqual(result?.id, "now")
    }

    // MARK: - Priority 3: latest known visible semester

    func test_default_fallsBackToLatestVisibleSemester_whenNeitherUpcomingNorCurrent() {
        let semesters = [
            Self.semester(id: "old", startDaysFromNow: -300, endDaysFromNow: -200),
            Self.semester(id: "newer-past", startDaysFromNow: -90, endDaysFromNow: -30)
        ]
        let result = SemesterSelector.defaultSemester(in: semesters, now: Self.now)
        XCTAssertEqual(result?.id, "newer-past", "chronologically latest visible wins")
    }

    // MARK: - Empty / hidden-only

    func test_default_returnsNil_whenNoVisibleSemesters() {
        let semesters = [
            Self.semester(id: "h1", startDaysFromNow: -10, endDaysFromNow: 60, visible: false),
            Self.semester(id: "h2", startDaysFromNow: 30, endDaysFromNow: 120, visible: false)
        ]
        let result = SemesterSelector.defaultSemester(in: semesters, now: Self.now)
        XCTAssertNil(result)
    }

    func test_default_returnsNil_whenInputEmpty() {
        let result = SemesterSelector.defaultSemester(in: [], now: Self.now)
        XCTAssertNil(result)
    }

    // MARK: - Timetable default: current semester

    func test_current_prefersServerFlagOverUpcoming() {
        let semesters = [
            Self.semester(id: "next", startDaysFromNow: 30, endDaysFromNow: 200),
            Self.semester(id: "flagged", startDaysFromNow: -50, endDaysFromNow: 20, isCurrent: true)
        ]
        XCTAssertEqual(SemesterSelector.currentSemester(in: semesters, now: Self.now)?.id, "flagged")
    }

    func test_current_fallsBackToSemesterContainingNow() {
        let semesters = [
            Self.semester(id: "past", startDaysFromNow: -300, endDaysFromNow: -100),
            Self.semester(id: "running", startDaysFromNow: -50, endDaysFromNow: 20),
            Self.semester(id: "next", startDaysFromNow: 30, endDaysFromNow: 200)
        ]
        XCTAssertEqual(SemesterSelector.currentSemester(in: semesters, now: Self.now)?.id, "running")
    }

    func test_current_ignoresHiddenAndFallsBackToLatest() {
        let semesters = [
            Self.semester(id: "hidden", startDaysFromNow: -50, endDaysFromNow: 20, visible: false, isCurrent: true),
            Self.semester(id: "old", startDaysFromNow: -300, endDaysFromNow: -200),
            Self.semester(id: "newer", startDaysFromNow: -150, endDaysFromNow: -100)
        ]
        XCTAssertEqual(SemesterSelector.currentSemester(in: semesters, now: Self.now)?.id, "newer")
        XCTAssertNil(SemesterSelector.currentSemester(in: [], now: Self.now))
    }
}
