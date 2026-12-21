//
//  HomePinCandidatesTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class HomePinCandidatesTests: XCTestCase {
    private func course(_ id: String, _ title: String, studyGroup: Bool = false) -> Course {
        Course(id: id, orgId: "org", title: title, isStudyGroup: studyGroup)
    }

    func test_offersCurrentSemesterAndStudyGroupsOnly() {
        let current = self.course("c1", "Aktuell")
        let past = self.course("c2", "Vergangen")
        let group = self.course("sg", "Lerngruppe", studyGroup: true)

        let rows = HomeCoverViewModel.pinCandidates(
            currentCourses: [current],
            allCourses: [current, past, group],
            pinnedIds: []
        )

        XCTAssertEqual(rows.map(\.id), ["c1", "sg"])
        XCTAssertEqual(rows.map(\.isStudyGroup), [false, true])
    }

    func test_pinnedCourseFromEarlierSemesterStaysOffered() {
        // A pin stays until the user removes it – the editor is where that
        // happens, so the course must still be listed there.
        let current = self.course("c1", "Aktuell")
        let pinnedPast = self.course("c2", "Angepinnt")

        let rows = HomeCoverViewModel.pinCandidates(
            currentCourses: [current],
            allCourses: [current, pinnedPast],
            pinnedIds: ["c2"]
        )

        XCTAssertEqual(rows.map(\.id), ["c1", "c2"])
    }

    func test_pinnedCurrentCourseIsNotDuplicated() {
        let current = self.course("c1", "Aktuell")

        let rows = HomeCoverViewModel.pinCandidates(
            currentCourses: [current],
            allCourses: [current],
            pinnedIds: ["c1"]
        )

        XCTAssertEqual(rows.map(\.id), ["c1"])
    }
}
