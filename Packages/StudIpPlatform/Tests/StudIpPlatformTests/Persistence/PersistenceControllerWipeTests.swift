//
//  PersistenceControllerWipeTests.swift
//  StudIpPlatform / Tests / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Guards tenant-wipe completeness:
//  `deleteAllData(forOrgId:)` must clear *every* org-scoped entity – most
//  importantly the private inbox `CDMessage` – not a hand-maintained subset.
//
//  iOS-only: the SPM CLI on macOS does not compile `.xcdatamodeld` → these
//  run under `xcodebuild test` on the simulator (same gate as the other
//  Core Data tests).
//

#if os(iOS)

    import CoreData
    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class PersistenceControllerWipeTests: XCTestCase {
        /// The wipe must cover the full set of tenant-scoped entities. We pin
        /// it model-derived: every entity that has an `orgId` attribute is
        /// covered, and (today) *every* entity in the model is org-scoped, so
        /// the coverage set equals the entity count. If a future entity adds
        /// PII without an `orgId`, this fails – forcing a deliberate decision.
        func test_deleteAllData_coversEveryOrgScopedEntity() {
            let controller = PersistenceController(inMemory: true)
            let model = controller.container.managedObjectModel
            let wiped = Set(PersistenceController.orgScopedEntityNames(in: model))

            // Known PII / tenant entities that MUST be wiped on logout + GDPR delete.
            let mustWipe: Set = [
                "CDMessage", "CDAnnouncement", "CDCourse", "CDEvent", "CDFileRef",
                "CDFolder", "CDUserProfile", "CDScheduleSlot", "CDSemester",
                "CDSessionState", "CDSyncOperation",
                "CDBlubberThread", "CDBlubberComment", "CDBlubberOutboxItem",
                "CDForumDiscussion", "CDForumPosting"
            ]
            XCTAssertTrue(
                mustWipe.isSubset(of: wiped),
                "Tenant wipe misses entities: \(mustWipe.subtracting(wiped))"
            )

            // The private inbox in particular must never survive (the core of this guard).
            XCTAssertTrue(wiped.contains("CDMessage"), "Private inbox (CDMessage) escapes the wipe")

            // Every entity must be wiped – a future PII entity that forgets
            // `orgId` would surface here.
            let allEntities = Set(model.entities.compactMap(\.name))
            let escaping = allEntities.subtracting(wiped)
            XCTAssertTrue(escaping.isEmpty, "Entities escape the tenant wipe: \(escaping)")
        }

        /// End-to-end: a private message of org A is gone after the wipe, while
        /// org B's data is untouched (tenant-scoped delete).
        func test_deleteAllData_removesPrivateMessages_scopedToOrg() async throws {
            let controller = PersistenceController(inMemory: true)
            let repo = CoreDataMessageRepository(controller: controller)

            try await repo.upsert(Self.message(id: "m1", orgId: "orgA"))
            try await repo.upsert(Self.message(id: "m2", orgId: "orgB"))

            try await controller.deleteAllData(forOrgId: "orgA")

            let remainingA = try await repo.all(forOrgId: "orgA")
            let remainingB = try await repo.all(forOrgId: "orgB")
            XCTAssertTrue(remainingA.isEmpty, "Private inbox of the wiped org survived deleteAllData")
            XCTAssertEqual(remainingB.map(\.id), ["m2"], "Other org's data must be untouched")
        }

        /// Recovery path for an unreadable store: a recreated store is usable
        /// again and holds none of the previous rows.
        func test_recreateStore_opensEmptyUsableStore() async throws {
            let controller = PersistenceController(inMemory: true)
            let repo = CoreDataMessageRepository(controller: controller)
            try await repo.upsert(Self.message(id: "m1", orgId: "orgA"))

            try controller.recreateStore()

            XCTAssertTrue(controller.isStoreLoaded)
            XCTAssertNil(controller.storeLoadError)
            let remaining = try await repo.all(forOrgId: "orgA")
            XCTAssertTrue(remaining.isEmpty)
            try await repo.upsert(Self.message(id: "m2", orgId: "orgA"))
            let afterWrite = try await repo.all(forOrgId: "orgA")
            XCTAssertEqual(afterWrite.map(\.id), ["m2"])
        }

        /// Deleted rows must not linger in free pages of the store file.
        func test_store_opensWithSecureDelete() throws {
            let controller = PersistenceController(inMemory: true)
            let store = try XCTUnwrap(controller.container.persistentStoreCoordinator.persistentStores.first)
            let pragmas = store.options?[NSSQLitePragmasOption] as? [String: String]
            XCTAssertEqual(pragmas?["secure_delete"], "ON")
        }

        private static func message(id: String, orgId: String) -> Message {
            Message(
                id: id, orgId: orgId, subject: "geheim", bodyHtml: "<p>x</p>",
                bodyPlain: "x", senderId: nil, isRead: false,
                mkdate: Date(timeIntervalSince1970: 1_700_000_000),
                chdate: Date(timeIntervalSince1970: 1_700_000_000)
            )
        }
    }

#endif
