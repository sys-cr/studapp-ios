//
//  CourseDisplayTitleTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests the wiring of `Course.displayTitle` onto
//  ``EventTitleCleaner``. The algorithm itself is covered by
//  ``EventTitleCleanerTests``; these cases just make sure the
//  computed property does call the cleaner and exposes the cleaned
//  string while leaving the raw `title` intact for API roundtrips.
//

@testable import StudIpCore
import XCTest

final class CourseDisplayTitleTests: StudIpTestCase {
    // MARK: - Cleaning happens

    func test_displayTitle_dropsStudIpCourseCode() {
        let course = Self.course(
            title: "Übung: TISS26.970 Berechenbarkeit – Praktische Algorithmen"
        )
        XCTAssertEqual(
            course.displayTitle,
            "Übung: Berechenbarkeit – Praktische Algorithmen"
        )
    }

    func test_displayTitle_keepsTypePrefix() {
        let course = Self.course(title: "Vorlesung: TISS26.413 Logik – Vertiefung")
        XCTAssertEqual(course.displayTitle, "Vorlesung: Logik – Vertiefung")
    }

    // MARK: - Raw title preserved

    func test_rawTitle_stillCarriesTheCourseCode() {
        let raw = "Praktikum: MASS26.774 Diskrete Mathematik I"
        let course = Self.course(title: raw)
        XCTAssertEqual(course.title, raw)
        XCTAssertEqual(course.displayTitle, "Praktikum: Diskrete Mathematik I")
    }

    // MARK: - Untouched when there is no code

    func test_displayTitle_passesThroughCleanTitles() {
        let course = Self.course(title: "Diskrete Mathematik")
        XCTAssertEqual(course.displayTitle, "Diskrete Mathematik")
    }

    // MARK: - Helper

    private static func course(title: String) -> Course {
        Course(
            id: "c-1",
            orgId: "dev",
            semesterId: "ws25-26",
            title: title
        )
    }
}
