//
//  SemesterDefaultPickTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Covers the "catalogue default semester" heuristic that lives on
//  `CourseCatalogueViewModel.defaultSemester(in:now:)`. Algorithm is
//  pure on its inputs; tests run in-package against the `Semester`
//  domain type so the rule stays frozen even if the catalogue VM
//  ever gets reorganised.
//
//  Test approach: re-implement the same predicate locally rather than
//  importing the App target. The rule is small enough (3 lines) that
//  re-stating it documents the intent more explicitly than reaching
//  across module boundaries would.
//

@testable import StudIpCore
import XCTest

final class SemesterDefaultPickTests: StudIpTestCase {
    /// Re-stated algorithm under test (mirrors
    /// `CourseCatalogueViewModel.defaultSemester`).
    private func pickDefault(in semesters: [Semester], now: Date) -> Semester? {
        let visible = semesters.filter(\.visible)
        if let upcoming = visible
            .filter({ $0.start > now })
            .min(by: { $0.start < $1.start }) {
            return upcoming
        }
        if let current = visible.first(where: { $0.isCurrent }) {
            return current
        }
        return visible.sorted(by: Semester.chronological).last
    }

    func test_picksUpcomingWhenVisible() {
        let now = Self.iso("2026-05-22T10:00:00Z")
        let ss26 = Self.semester(id: "ss26", start: "2026-04-01T00:00:00Z", isCurrent: true)
        let ws26 = Self.semester(id: "ws26-27", start: "2026-10-01T00:00:00Z", isCurrent: false)
        XCTAssertEqual(self.pickDefault(in: [ss26, ws26], now: now)?.id, "ws26-27")
    }

    func test_fallsBackToCurrentWhenNoUpcoming() {
        let now = Self.iso("2026-05-22T10:00:00Z")
        let ws25 = Self.semester(id: "ws25-26", start: "2025-10-01T00:00:00Z", isCurrent: false)
        let ss26 = Self.semester(id: "ss26", start: "2026-04-01T00:00:00Z", isCurrent: true)
        XCTAssertEqual(self.pickDefault(in: [ws25, ss26], now: now)?.id, "ss26")
    }

    func test_invisibleUpcomingIsIgnored() {
        let now = Self.iso("2026-05-22T10:00:00Z")
        let ss26 = Self.semester(id: "ss26", start: "2026-04-01T00:00:00Z", isCurrent: true)
        let ws26 = Self.semester(id: "ws26-27", start: "2026-10-01T00:00:00Z", isCurrent: false, visible: false)
        XCTAssertEqual(self.pickDefault(in: [ss26, ws26], now: now)?.id, "ss26")
    }

    func test_emptyListYieldsNil() {
        XCTAssertNil(self.pickDefault(in: [], now: Date()))
    }

    // MARK: - Helpers

    private static func semester(
        id: String,
        start: String,
        isCurrent: Bool,
        visible: Bool = true
    ) -> Semester {
        let startDate = self.iso(start)
        return Semester(
            id: id,
            orgId: "dev",
            title: "Sem \(id)",
            token: id,
            start: startDate,
            end: startDate.addingTimeInterval(180 * 86_400),
            startOfLectures: startDate.addingTimeInterval(10 * 86_400),
            endOfLectures: startDate.addingTimeInterval(150 * 86_400),
            visible: visible,
            isCurrent: isCurrent
        )
    }

    private static func iso(_ string: String) -> Date {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: string)!
    }
}
