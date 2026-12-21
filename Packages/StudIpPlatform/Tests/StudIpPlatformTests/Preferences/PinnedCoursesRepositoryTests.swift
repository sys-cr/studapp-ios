//
//  PinnedCoursesRepositoryTests.swift
//  StudIpPlatformTests / Preferences
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpPlatform
import XCTest

@MainActor
final class PinnedCoursesRepositoryTests: XCTestCase {
    private let suiteName = "pinned-courses-repository-tests"
    private var defaults: UserDefaults!

    override func setUp() async throws {
        self.defaults = UserDefaults(suiteName: self.suiteName)
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }

    override func tearDown() async throws {
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }

    func test_unboundStoreReadsEmptyAndIgnoresWrites() {
        let repository = PinnedCoursesRepository(defaults: self.defaults)
        repository.pin("c1")
        XCTAssertEqual(repository.pinned(), [])
    }

    func test_pinKeepsInsertionOrderWithoutDuplicates() {
        let repository = PinnedCoursesRepository(defaults: self.defaults)
        repository.activate(orgId: "org1")
        repository.pin("c1")
        repository.pin("c2")
        XCTAssertEqual(repository.pin("c1"), ["c1", "c2"])
        XCTAssertEqual(repository.unpin("c1"), ["c2"])
        XCTAssertEqual(repository.unpin("missing"), ["c2"])
    }

    func test_pinsAreScopedPerOrg() {
        let repository = PinnedCoursesRepository(defaults: self.defaults)
        repository.activate(orgId: "org1")
        repository.pin("c1")
        repository.activate(orgId: "org2")
        XCTAssertEqual(repository.pinned(), [])
        repository.activate(orgId: "org1")
        XCTAssertEqual(repository.pinned(), ["c1"])
    }

    func test_legacyValueIsAdoptedByFirstOrgOnly() {
        self.defaults.set(["legacy"], forKey: "home.quick_actions.pinned_courses.v1")
        let repository = PinnedCoursesRepository(defaults: self.defaults)
        repository.activate(orgId: "org1")
        XCTAssertEqual(repository.pinned(), ["legacy"])
        repository.activate(orgId: "org2")
        XCTAssertEqual(repository.pinned(), [])
    }

    func test_clearAndDeactivate() {
        let repository = PinnedCoursesRepository(defaults: self.defaults)
        repository.activate(orgId: "org1")
        repository.pin("c1")
        repository.clear()
        XCTAssertEqual(repository.pinned(), [])
        repository.pin("c2")
        repository.deactivate()
        XCTAssertEqual(repository.pinned(), [])
    }

    func test_changesPostNotification() {
        let repository = PinnedCoursesRepository(defaults: self.defaults)
        repository.activate(orgId: "org1")
        let expectation = expectation(forNotification: PinnedCoursesRepository.didChangeNotification, object: nil)
        repository.pin("c1")
        wait(for: [expectation], timeout: 1)
    }
}
