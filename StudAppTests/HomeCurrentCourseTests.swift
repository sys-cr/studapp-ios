//
//  HomeCurrentCourseTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The "current course" tile: the course of the next session, else the
//  first course of the current semester.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class HomeCurrentCourseTests: XCTestCase {
    func test_theNextSessionsCourseIsShown() {
        let courses = [Self.course("a", "Analysis"), Self.course("b", "Biologie")]
        let events = [
            Self.event("e2", courseId: "a", in: 7_200),
            Self.event("e1", courseId: "b", in: 3_600)
        ]
        XCTAssertEqual(HomeCoverViewModel.currentCourse(upcoming: events, currentCourses: courses)?.id, "b")
    }

    func test_withoutSessionsTheFirstCourseByTitleIsShown() {
        let courses = [Self.course("b", "Biologie"), Self.course("a", "Analysis")]
        XCTAssertEqual(HomeCoverViewModel.currentCourse(upcoming: [], currentCourses: courses)?.id, "a")
    }

    func test_sessionsOfOtherCoursesAreSkipped_andNoCourseMeansNoTile() {
        let events = [Self.event("e1", courseId: "elsewhere", in: 60)]
        XCTAssertNil(HomeCoverViewModel.currentCourse(upcoming: events, currentCourses: []))
    }

    func test_theTileCarriesTheCoursesPicture() throws {
        let picture = try XCTUnwrap(URL(string: "https://studip.example.org/pictures/course/a_medium.png"))
        let course = Self.course("a", "Analysis", picture: picture)
        XCTAssertEqual(HomeCoverViewModel.currentCourse(upcoming: [], currentCourses: [course])?.avatarURL, picture)
    }

    private static func course(_ id: String, _ title: String, picture: URL? = nil) -> Course {
        Course(id: id, orgId: "org", title: title, avatarURL: picture)
    }

    private static func event(_ id: String, courseId: String, in seconds: TimeInterval) -> Event {
        Event(
            id: id,
            orgId: "org",
            courseId: courseId,
            title: "Termin",
            start: Date(timeIntervalSinceNow: seconds),
            end: Date(timeIntervalSinceNow: seconds + 5_400),
            mkdate: Date(),
            chdate: Date()
        )
    }
}
