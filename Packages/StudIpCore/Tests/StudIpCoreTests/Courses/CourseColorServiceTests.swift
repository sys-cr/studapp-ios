//
//  CourseColorServiceTests.swift
//  StudIpCoreTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Changing a course's colour stays on the device and is remembered as the
//  person's own choice.
//

@testable import StudIpCore
import XCTest

final class CourseColorServiceTests: StudIpTestCase {
    func test_theColourIsStoredAndTheChoiceRecorded() async throws {
        let courses = RecordingCourseRepository()
        let choices = ChoiceLog()
        let service = CourseColorService(courseRepository: courses) { await choices.add($0, $1) }

        try await service.setColorGroup(5, courseId: "c-1", orgId: "demo")

        let updates = await courses.updates
        XCTAssertEqual(updates.map(\.group), [5])
        XCTAssertEqual(updates.map(\.id), ["c-1"])
        let recorded = await choices.entries
        XCTAssertEqual(recorded.map(\.courseId), ["c-1"])
        XCTAssertEqual(recorded.map(\.orgId), ["demo"])
    }

    func test_aGroupOutsideStudIPsColoursChangesNothing() async throws {
        let courses = RecordingCourseRepository()
        let choices = ChoiceLog()
        let service = CourseColorService(courseRepository: courses) { await choices.add($0, $1) }

        do {
            try await service.setColorGroup(9, courseId: "c-1", orgId: "demo")
            XCTFail("expected a failure")
        } catch {}

        let updates = await courses.updates
        let recorded = await choices.entries
        XCTAssertTrue(updates.isEmpty)
        XCTAssertTrue(recorded.isEmpty)
    }
}

private actor ChoiceLog {
    private(set) var entries: [(courseId: String, orgId: String)] = []

    func add(_ courseId: String, _ orgId: String) {
        self.entries.append((courseId, orgId))
    }
}

private actor RecordingCourseRepository: CourseRepository {
    private(set) var updates: [(group: Int, id: String)] = []

    func upsert(_: Course) async throws {}
    func upsertAll(_: [Course]) async throws {}
    func find(id _: String, orgId _: String) async throws -> Course? {
        nil
    }

    func all(forOrgId _: String) async throws -> [Course] {
        []
    }

    func forSemester(_: String, orgId _: String) async throws -> [Course] {
        []
    }

    func replaceAllForSemester(_: String, orgId _: String, with _: [Course]) async throws {}
    func updateColorGroup(_ value: Int, id: String, orgId _: String) async throws {
        self.updates.append((value, id))
    }

    func deleteAll(forOrgId _: String) async throws {}
}
