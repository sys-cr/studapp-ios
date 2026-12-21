//
//  PendingEnrolmentStoreTests.swift
//  StudIpPlatformTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Where the open enrolments survive between two background runs: one
//  list per organisation, at most ten rows, and nothing left behind when
//  the last one goes.
//

import StudIpCore
@testable import StudIpPlatform
import XCTest

final class PendingEnrolmentStoreTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var defaults: UserDefaults!
    private var suiteName: String!
    private var store: PendingEnrolmentStore!

    override func setUp() {
        super.setUp()
        self.suiteName = "test.de.studapp2.open.enrolment-store.\(UUID().uuidString)"
        self.defaults = UserDefaults(suiteName: self.suiteName)
        self.store = PendingEnrolmentStore(defaults: self.defaults, now: { Self.now })
    }

    override func tearDown() {
        self.defaults.removePersistentDomain(forName: self.suiteName)
        self.defaults = nil
        super.tearDown()
    }

    func test_add_thenLoad_returnsTheRow() {
        self.store.add(courseId: "c-1", courseTitle: "Algorithmik", forOrgId: "org")

        let list = self.store.load(forOrgId: "org")

        XCTAssertEqual(list.map(\.courseId), ["c-1"])
        XCTAssertEqual(list.first?.courseTitle, "Algorithmik")
        XCTAssertEqual(list.first?.startedAt, Self.now)
        XCTAssertTrue(self.store.isFollowing(courseId: "c-1", forOrgId: "org"))
    }

    func test_eachOrganisationKeepsItsOwnList() {
        self.store.add(courseId: "c-1", courseTitle: "A", forOrgId: "org-1")

        XCTAssertTrue(self.store.load(forOrgId: "org-2").isEmpty)
        XCTAssertFalse(self.store.isFollowing(courseId: "c-1", forOrgId: "org-2"))
    }

    func test_add_staysWithinTheLimit() {
        for index in 0 ... PendingEnrolmentPolicy.limit {
            self.store.add(courseId: "c-\(index)", courseTitle: "C", forOrgId: "org")
        }

        XCTAssertEqual(self.store.load(forOrgId: "org").count, PendingEnrolmentPolicy.limit)
    }

    func test_remove_theLastRow_leavesNoKeyBehind() {
        self.store.add(courseId: "c-1", courseTitle: "A", forOrgId: "org")

        self.store.remove(courseId: "c-1", forOrgId: "org")

        XCTAssertTrue(self.store.load(forOrgId: "org").isEmpty)
        XCTAssertNil(self.defaults.data(forKey: PendingEnrolmentStore.keyPrefix + "org"))
    }

    func test_unreadableList_isDroppedInsteadOfActedOn() {
        self.defaults.set(Data("not json".utf8), forKey: PendingEnrolmentStore.keyPrefix + "org")

        XCTAssertTrue(self.store.load(forOrgId: "org").isEmpty)
        XCTAssertNil(
            self.defaults.data(forKey: PendingEnrolmentStore.keyPrefix + "org"),
            "a list this build cannot read is removed, not kept forever"
        )
    }
}
