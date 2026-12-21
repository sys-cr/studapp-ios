//
//  CourseColorChoicesTests.swift
//  StudIpPlatformTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Colours chosen in the app are remembered per institution and forgotten
//  with the rest of the local data, and they win over the colours the
//  calendar route brings.
//

import StudIpCore
@testable import StudIpPlatform
import XCTest

final class CourseColorChoicesTests: XCTestCase {
    private let suiteName = "course-color-choices-tests"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        self.defaults = UserDefaults(suiteName: self.suiteName)
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }

    override func tearDown() {
        self.defaults.removePersistentDomain(forName: self.suiteName)
        super.tearDown()
    }

    func test_aChoiceIsRememberedForItsInstitutionOnly() {
        let choices = CourseColorChoices(defaults: self.defaults)
        choices.record(courseId: "c-1", orgId: "demo")

        XCTAssertTrue(choices.isChosen(courseId: "c-1", orgId: "demo"))
        XCTAssertFalse(choices.isChosen(courseId: "c-1", orgId: "nord"))
        XCTAssertFalse(choices.isChosen(courseId: "c-2", orgId: "demo"))
    }

    func test_serverGroups_fillTheStore_butAChosenColourStays() async throws {
        let repository = CoreDataCourseRepository(controller: PersistenceController(inMemory: true))
        try await repository.upsertAll([
            Course(id: "c-1", orgId: "org", title: "Mathematik I", colorGroup: 0),
            Course(id: "c-2", orgId: "org", title: "Physik", colorGroup: 2)
        ])
        let choices = CourseColorChoices(defaults: self.defaults)
        choices.record(courseId: "c-2", orgId: "org")

        await choices.applyServerGroups(["c-1": 4, "c-2": 7, "unknown": 3], orgId: "org", courseRepository: repository)

        let first = try await repository.find(id: "c-1", orgId: "org")
        let second = try await repository.find(id: "c-2", orgId: "org")
        let unknown = try await repository.find(id: "unknown", orgId: "org")
        XCTAssertEqual(first?.colorGroup, 4)
        XCTAssertEqual(second?.colorGroup, 2, "the colour chosen in the app wins")
        XCTAssertNil(unknown, "a course not in the store is left for the course sync")
    }

    func test_clearingForgetsEveryInstitution() {
        let choices = CourseColorChoices(defaults: self.defaults)
        choices.record(courseId: "c-1", orgId: "demo")
        choices.record(courseId: "c-9", orgId: "nord")

        choices.clearAll()

        XCTAssertFalse(choices.isChosen(courseId: "c-1", orgId: "demo"))
        XCTAssertFalse(choices.isChosen(courseId: "c-9", orgId: "nord"))
    }
}
