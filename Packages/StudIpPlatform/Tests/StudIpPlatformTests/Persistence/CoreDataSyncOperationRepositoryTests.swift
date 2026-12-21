//
//  CoreDataSyncOperationRepositoryTests.swift
//  StudIpPlatform / Tests / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests against the Core Data implementation of the
//  SyncOperationRepository protocol.
//
//  iOS-only test gate (see `CoreDataSessionStateRepositoryTests`).
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataSyncOperationRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataSyncOperationRepository {
            let controller = PersistenceController(inMemory: true)
            return CoreDataSyncOperationRepository(controller: controller)
        }

        // MARK: - Lookup

        func test_find_returnsNilForUnknownPair() async throws {
            let repo = self.makeRepo()

            let found = try await repo.find(orgId: "dev", resource: .courses)

            XCTAssertNil(found)
        }

        func test_upsert_thenFind_roundtrip() async throws {
            let repo = self.makeRepo()
            let now = Date(timeIntervalSince1970: 1_000_000)
            let op = PersistenceTestFixtures.successfulSync(
                resource: .courses,
                successAt: now
            )

            try await repo.upsert(op)
            let found = try await repo.find(orgId: "dev", resource: .courses)

            let unwrapped = try XCTUnwrap(found)
            XCTAssertEqual(unwrapped.resource, .courses)
            let lastSuccess = try XCTUnwrap(unwrapped.lastSuccessAt)
            XCTAssertEqual(
                lastSuccess.timeIntervalSince1970,
                now.timeIntervalSince1970,
                accuracy: 0.001
            )
            XCTAssertEqual(unwrapped.status, .idle)
        }

        // MARK: - Upsert-Semantik

        func test_upsert_secondTime_replacesFirst() async throws {
            let repo = self.makeRepo()
            let early = PersistenceTestFixtures.successfulSync(
                resource: .courses,
                successAt: Date(timeIntervalSince1970: 1_000_000)
            )
            var late = early
            late.lastSuccessAt = Date(timeIntervalSince1970: 2_000_000)
            late.status = .running

            try await repo.upsert(early)
            try await repo.upsert(late)
            let found = try await repo.find(orgId: "dev", resource: .courses)

            let unwrapped = try XCTUnwrap(found)
            let lastSuccess = try XCTUnwrap(unwrapped.lastSuccessAt)
            XCTAssertEqual(
                lastSuccess.timeIntervalSince1970,
                2_000_000,
                accuracy: 0.001
            )
            XCTAssertEqual(unwrapped.status, .running)
        }

        // MARK: - All-Lookup

        func test_all_returnsAllForOrg_sortedByResource() async throws {
            let repo = self.makeRepo()
            let now = Date()
            try await repo.upsert(PersistenceTestFixtures.idleSync(resource: .news, now: now))
            try await repo.upsert(PersistenceTestFixtures.idleSync(resource: .courses, now: now))
            try await repo.upsert(PersistenceTestFixtures.idleSync(resource: .events, now: now))

            let all = try await repo.all(forOrgId: "dev")

            XCTAssertEqual(
                all.map(\.resource),
                [.courses, .events, .news],
                "Sortierung sollte alphabetisch nach resource.rawValue sein"
            )
        }

        func test_all_returnsEmptyForUnknownOrg() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.idleSync(resource: .courses))

            let all = try await repo.all(forOrgId: "tu-sued")

            XCTAssertTrue(all.isEmpty)
        }

        // MARK: - Tenant-Isolation

        func test_deleteAll_removesAllForOrg() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.idleSync(orgId: "dev", resource: .courses))
            try await repo.upsert(PersistenceTestFixtures.idleSync(orgId: "dev", resource: .news))

            try await repo.deleteAll(forOrgId: "dev")
            let remaining = try await repo.all(forOrgId: "dev")

            XCTAssertTrue(remaining.isEmpty)
        }

        func test_deleteAll_doesNotAffectOtherOrg() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.idleSync(orgId: "dev", resource: .courses))
            try await repo.upsert(PersistenceTestFixtures.idleSync(orgId: "nord", resource: .courses))

            try await repo.deleteAll(forOrgId: "dev")
            let nord = try await repo.all(forOrgId: "nord")
            let dev = try await repo.all(forOrgId: "dev")

            XCTAssertEqual(nord.count, 1, "nord-Records dürfen nicht angefasst werden")
            XCTAssertTrue(dev.isEmpty)
        }
    }

#endif
