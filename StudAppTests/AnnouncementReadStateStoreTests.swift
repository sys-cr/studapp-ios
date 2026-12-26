//
//  AnnouncementReadStateStoreTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import XCTest

@MainActor
final class AnnouncementReadStateStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "announcement-read-state-tests"

    override func setUp() async throws {
        self.defaults = UserDefaults(suiteName: self.suiteName)
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }

    override func tearDown() async throws {
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }

    func test_readIdsRoundTripPerOrg() {
        AnnouncementReadStateStore.persistReadIds(["a", "b"], forOrgId: "org1", defaults: self.defaults)
        XCTAssertEqual(AnnouncementReadStateStore.loadReadIds(forOrgId: "org1", defaults: self.defaults), ["a", "b"])
        XCTAssertTrue(AnnouncementReadStateStore.loadReadIds(forOrgId: "org2", defaults: self.defaults).isEmpty)
    }

    func test_markRead_addsToTheStoredSet() {
        AnnouncementReadStateStore.persistReadIds(["a"], forOrgId: "org1", defaults: self.defaults)
        AnnouncementReadStateStore.markRead("b", orgId: "org1", defaults: self.defaults)
        XCTAssertEqual(AnnouncementReadStateStore.loadReadIds(forOrgId: "org1", defaults: self.defaults), ["a", "b"])
    }

    func test_persistPostsChangeNotificationWithOrg() {
        let expectation = expectation(
            forNotification: AnnouncementReadStateStore.readStateDidChangeNotification,
            object: nil
        ) { $0.userInfo?["orgId"] as? String == "org1" }
        AnnouncementReadStateStore.persistReadIds(["a"], forOrgId: "org1", defaults: self.defaults)
        wait(for: [expectation], timeout: 1)
    }
}
