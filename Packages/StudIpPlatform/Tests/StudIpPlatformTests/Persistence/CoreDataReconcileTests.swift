//
//  CoreDataReconcileTests.swift
//  StudIpPlatform / Tests / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  `reconcileAll` replaces one org's rows with a complete server result:
//  rows missing from it are deleted, other orgs stay untouched.
//
//  iOS-only like the other Core Data tests.
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataReconcileTests: XCTestCase {
        private let otherOrg = "org-other"

        func test_announcements_reconcile_deletesMissingRows_keepsOtherOrgs() async throws {
            let repo = CoreDataAnnouncementRepository(controller: PersistenceController(inMemory: true))
            let orgId = PersistenceTestFixtures.devOrg.id
            try await repo.upsertAll([
                PersistenceTestFixtures.announcement(id: "keep"),
                PersistenceTestFixtures.announcement(id: "gone"),
                PersistenceTestFixtures.announcement(id: "gone", orgId: self.otherOrg)
            ])

            try await repo.reconcileAll(
                [
                    PersistenceTestFixtures.announcement(id: "keep", topic: "Updated"),
                    PersistenceTestFixtures.announcement(id: "new")
                ],
                orgId: orgId
            )

            let rows = try await repo.all(forOrgId: orgId)
            XCTAssertEqual(Set(rows.map(\.id)), ["keep", "new"])
            XCTAssertEqual(rows.first { $0.id == "keep" }?.topic, "Updated")
            let other = try await repo.all(forOrgId: self.otherOrg)
            XCTAssertEqual(other.map(\.id), ["gone"])
        }

        func test_events_reconcileWithEmptyResult_clearsOrg() async throws {
            let repo = CoreDataEventRepository(controller: PersistenceController(inMemory: true))
            let orgId = PersistenceTestFixtures.devOrg.id
            try await repo.upsertAll([
                PersistenceTestFixtures.event(id: "e1"),
                PersistenceTestFixtures.event(id: "e2", orgId: self.otherOrg)
            ])

            try await repo.reconcileAll([], orgId: orgId)

            let rows = try await repo.all(forOrgId: orgId)
            XCTAssertTrue(rows.isEmpty)
            let other = try await repo.all(forOrgId: self.otherOrg)
            XCTAssertEqual(other.map(\.id), ["e2"])
        }

        func test_messages_reconcile_largeKeepSet_deletesOnlyMissing() async throws {
            let repo = CoreDataMessageRepository(controller: PersistenceController(inMemory: true))
            let orgId = PersistenceTestFixtures.devOrg.id
            let fresh = (0 ..< 1_200).map { PersistenceTestFixtures.message(id: "m\($0)") }
            try await repo.upsertAll(fresh + [PersistenceTestFixtures.message(id: "deleted")])

            try await repo.reconcileAll(fresh, orgId: orgId)

            let rows = try await repo.all(forOrgId: orgId)
            XCTAssertEqual(rows.count, 1_200)
            XCTAssertFalse(rows.contains { $0.id == "deleted" })
        }

        func test_syncOperation_roundtripsLastFullSyncAt() async throws {
            let repo = CoreDataSyncOperationRepository(controller: PersistenceController(inMemory: true))
            let stamp = Date(timeIntervalSince1970: 1_800_000_000)
            try await repo.upsert(SyncOperation(
                orgId: "dev", resource: .events, lastSuccessAt: stamp, lastAttemptAt: stamp, lastFullSyncAt: stamp
            ))

            let found = try await repo.find(orgId: "dev", resource: .events)

            XCTAssertEqual(found?.lastFullSyncAt, stamp)
        }
    }

#endif
