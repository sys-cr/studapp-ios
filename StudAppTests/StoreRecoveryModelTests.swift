//
//  StoreRecoveryModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class StoreRecoveryModelTests: XCTestCase {
    /// The store is empty before the rest of the reset runs, which signs out.
    func test_recover_emptiesTheStoreThenCompletesTheReset() async throws {
        let controller = PersistenceController(inMemory: true)
        let courses = CoreDataCourseRepository(controller: controller)
        try await courses.upsert(Course(id: "c1", orgId: "org", title: "Analysis"))
        var coursesAtReset: [Int] = []
        let model = StoreRecoveryModel(persistence: controller) {
            await coursesAtReset.append((try? courses.all(forOrgId: "org").count) ?? -1)
        }

        await model.recover()

        XCTAssertEqual(coursesAtReset, [0])
        XCTAssertEqual(model.phase, .idle)
    }
}
