//
//  CourseLayoutRepositoryTests.swift
//  StudIpPlatformTests / Preferences
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  One default for every course and a deviation for the ones the person
//  arranged: which of the two a page follows, what "apply to all" does to
//  the deviations, and what the sign-out leaves behind.
//

import StudIpCore
@testable import StudIpPlatform
import XCTest

@MainActor
final class CourseLayoutRepositoryTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var repository: CourseLayoutRepository!

    override func setUp() {
        super.setUp()
        self.suiteName = "test.de.studapp2.open.course-layout.\(UUID().uuidString)"
        self.defaults = UserDefaults(suiteName: self.suiteName)
        self.repository = CourseLayoutRepository(defaults: self.defaults)
        self.repository.activate(orgId: "org")
    }

    override func tearDown() {
        self.defaults.removePersistentDomain(forName: self.suiteName)
        self.defaults = nil
        super.tearDown()
    }

    private var hiddenFiles: CourseCardLayout {
        CourseCardLayout.appDefault.setting(.files, visible: false)
    }

    func test_withoutAnythingStoredEveryCourseFollowsTheApp() {
        XCTAssertEqual(self.repository.effectiveLayout(courseId: "c-1"), .appDefault)
        XCTAssertFalse(self.repository.hasOwnLayout(courseId: "c-1"))
    }

    func test_aCoursesOwnArrangementReachesOnlyThatCourse() {
        self.repository.saveCourseLayout(self.hiddenFiles, courseId: "c-1")

        XCTAssertEqual(self.repository.effectiveLayout(courseId: "c-1"), self.hiddenFiles)
        XCTAssertEqual(self.repository.effectiveLayout(courseId: "c-2"), .appDefault)
        XCTAssertTrue(self.repository.hasOwnLayout(courseId: "c-1"))
    }

    func test_theDefaultReachesEveryCourseWithoutItsOwn() {
        self.repository.applyToAllCourses(self.hiddenFiles)

        XCTAssertEqual(self.repository.effectiveLayout(courseId: "c-2"), self.hiddenFiles)
        XCTAssertEqual(self.repository.defaultLayout(), self.hiddenFiles)
    }

    func test_applyingToAllCoursesDropsTheDeviations() {
        let other = CourseCardLayout.appDefault.setting(.tools, visible: false)
        self.repository.saveCourseLayout(other, courseId: "c-1")

        self.repository.applyToAllCourses(self.hiddenFiles)

        XCTAssertEqual(
            self.repository.effectiveLayout(courseId: "c-1"), self.hiddenFiles,
            "a course arranged earlier follows the new default"
        )
        XCTAssertFalse(self.repository.hasOwnLayout(courseId: "c-1"))
    }

    func test_resettingOneCourseLeavesTheDefaultAlone() {
        self.repository.applyToAllCourses(self.hiddenFiles)
        self.repository.saveCourseLayout(.appDefault, courseId: "c-1")

        self.repository.resetCourse(courseId: "c-1")

        XCTAssertEqual(self.repository.effectiveLayout(courseId: "c-1"), self.hiddenFiles)
        XCTAssertEqual(self.repository.defaultLayout(), self.hiddenFiles)
    }

    func test_resettingEverythingGoesBackToTheApp() {
        self.repository.applyToAllCourses(self.hiddenFiles)
        self.repository.saveCourseLayout(.appDefault, courseId: "c-1")

        self.repository.resetAll()

        XCTAssertEqual(self.repository.defaultLayout(), .appDefault)
        XCTAssertFalse(self.repository.hasOwnLayout(courseId: "c-1"))
    }

    func test_eachOrganisationArrangesItsOwnCourses() {
        self.repository.saveCourseLayout(self.hiddenFiles, courseId: "c-1")

        self.repository.activate(orgId: "other-org")

        XCTAssertEqual(self.repository.effectiveLayout(courseId: "c-1"), .appDefault)
    }

    func test_signingOutLeavesNothingBehind() {
        self.repository.applyToAllCourses(self.hiddenFiles)
        self.repository.saveCourseLayout(.appDefault, courseId: "c-1")

        self.repository.clear()

        let keys = self.defaults.dictionaryRepresentation().keys
        XCTAssertFalse(keys.contains { $0.hasPrefix(CourseLayoutRepository.defaultKeyPrefix) })
        XCTAssertFalse(keys.contains { $0.hasPrefix(CourseLayoutRepository.courseKeyPrefix) })
    }

    func test_withoutASessionNothingIsWritten() {
        self.repository.deactivate()

        self.repository.saveCourseLayout(self.hiddenFiles, courseId: "c-1")

        XCTAssertEqual(self.repository.effectiveLayout(courseId: "c-1"), .appDefault)
        XCTAssertTrue(self.defaults.dictionaryRepresentation().keys.contains {
            $0.hasPrefix(CourseLayoutRepository.courseKeyPrefix)
        } == false)
    }
}
