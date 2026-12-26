//
//  SpotlightReindexCoordinatorTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import CoreSpotlight
@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

final class SpotlightReindexCoordinatorTests: XCTestCase {
    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: SpotlightPreference.key)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: SpotlightPreference.key)
        super.tearDown()
    }

    /// Titles handed to the index after one run.
    private func indexedTitles(signOutFirst: Bool = false) async throws -> [String] {
        let controller = PersistenceController(inMemory: true)
        let courses = CoreDataCourseRepository(controller: controller)
        try await courses.upsert(Course(id: "c1", orgId: "org", title: "Analysis"))
        let index = TitleRecordingIndex(name: "probe.reindex")
        let epoch = SessionEpoch()
        let coordinator = SpotlightReindexCoordinator(
            courseRepository: courses,
            announcementRepository: CoreDataAnnouncementRepository(controller: controller),
            fileRefRepository: CoreDataFileRefRepository(controller: controller),
            indexer: SpotlightIndexer(index: index),
            sessionEpoch: epoch
        )
        let token = epoch.current
        if signOutFirst { epoch.advance() }

        await coordinator.reindex(orgId: "org", epoch: token)
        return index.titles
    }

    func test_reindex_handsTheStoredCoursesToTheSearch() async throws {
        let titles = try await self.indexedTitles()
        XCTAssertEqual(titles, ["Analysis"])
    }

    /// A run overtaken by the sign-out must not bring the items back.
    func test_reindex_afterASignOut_indexesNothing() async throws {
        let titles = try await self.indexedTitles(signOutFirst: true)
        XCTAssertEqual(titles, [])
    }

    func test_reindex_withTheSearchSwitchedOff_indexesNothing() async throws {
        UserDefaults.standard.set(false, forKey: SpotlightPreference.key)
        let titles = try await self.indexedTitles()
        XCTAssertEqual(titles, [])
    }
}

/// Keeps the titles instead of touching Spotlight.
private final class TitleRecordingIndex: CSSearchableIndex, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []

    var titles: [String] {
        self.lock.withLock { self.recorded }
    }

    override func indexSearchableItems(_ items: [CSSearchableItem], completionHandler: ((Error?) -> Void)? = nil) {
        self.lock.withLock { self.recorded += items.compactMap(\.attributeSet.title) }
        completionHandler?(nil)
    }

    override func deleteSearchableItems(
        withDomainIdentifiers _: [String], completionHandler: ((Error?) -> Void)? = nil
    ) {
        completionHandler?(nil)
    }
}
