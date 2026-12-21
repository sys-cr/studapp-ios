//
// CoreDataMessageRepositoryTests.swift
// StudIpPlatform / Tests / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Tests against the Core Data implementation of the MessageRepository
// protocol.
//
// iOS-only gate: Core Data in SPM on the macOS host does not currently
// run stably with our `Bundle.module` path.
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataMessageRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataMessageRepository {
            let controller = PersistenceController(inMemory: true)
            return CoreDataMessageRepository(controller: controller)
        }

        // MARK: - Lookup

        func test_find_returnsNilForUnknownId() async throws {
            let repo = self.makeRepo()

            let found = try await repo.find(id: "missing", orgId: "dev")

            XCTAssertNil(found)
        }

        func test_upsert_thenFind_roundtrip() async throws {
            let repo = self.makeRepo()
            let msg = PersistenceTestFixtures.message(
                id: "m1",
                subject: "Klausurplan",
                bodyHtml: "<p>OK</p>",
                bodyPlain: "OK",
                senderId: "u-1",
                isRead: false
            )

            try await repo.upsert(msg)
            let found = try await repo.find(id: "m1", orgId: "dev")

            let unwrapped = try XCTUnwrap(found)
            XCTAssertEqual(unwrapped.id, "m1")
            XCTAssertEqual(unwrapped.subject, "Klausurplan")
            // Privacy: message bodies are NEVER persisted – only metadata is
            // cached. The body always comes back empty from the local store
            // (it is fetched live from Stud.IP when a message is opened).
            XCTAssertEqual(unwrapped.bodyHtml, "")
            XCTAssertEqual(unwrapped.bodyPlain, "")
            XCTAssertEqual(unwrapped.senderId, "u-1")
            XCTAssertFalse(unwrapped.isRead)
        }

        func test_upsert_isIdempotent_replacesExisting() async throws {
            let repo = self.makeRepo()
            let initial = PersistenceTestFixtures.message(id: "m1", subject: "Alt")
            let updated = PersistenceTestFixtures.message(id: "m1", subject: "Neu")

            try await repo.upsert(initial)
            try await repo.upsert(updated)

            let all = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(all.count, 1)
            XCTAssertEqual(all.first?.subject, "Neu")
        }

        // MARK: - Bulk + sorting

        func test_upsertAll_storesAllAndIsIdempotent() async throws {
            let repo = self.makeRepo()
            let batch = [
                PersistenceTestFixtures.message(id: "m1"),
                PersistenceTestFixtures.message(id: "m2"),
                PersistenceTestFixtures.message(id: "m3")
            ]

            try await repo.upsertAll(batch)
            try await repo.upsertAll(batch)

            let all = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(all.count, 3)
            XCTAssertEqual(Set(all.map(\.id)), Set(["m1", "m2", "m3"]))
        }

        func test_all_returnsByMkdateDescending() async throws {
            let repo = self.makeRepo()
            let older = PersistenceTestFixtures.message(
                id: "old",
                mkdate: Date(timeIntervalSince1970: 1_700_000_000)
            )
            let newer = PersistenceTestFixtures.message(
                id: "new",
                mkdate: Date(timeIntervalSince1970: 1_710_000_000)
            )

            try await repo.upsertAll([older, newer])
            let all = try await repo.all(forOrgId: "dev")

            XCTAssertEqual(all.map(\.id), ["new", "old"])
        }

        // MARK: - Mark as read

        func test_setRead_togglesFlag_idempotent() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.message(id: "m1", isRead: false))

            try await repo.setRead(true, forId: "m1", orgId: "dev")
            let afterFirst = try await repo.find(id: "m1", orgId: "dev")
            XCTAssertTrue(try XCTUnwrap(afterFirst).isRead)

            // Idempotent: second call with the same value → flag stays true
            try await repo.setRead(true, forId: "m1", orgId: "dev")
            let afterSecond = try await repo.find(id: "m1", orgId: "dev")
            XCTAssertTrue(try XCTUnwrap(afterSecond).isRead)

            // Toggle back
            try await repo.setRead(false, forId: "m1", orgId: "dev")
            let afterThird = try await repo.find(id: "m1", orgId: "dev")
            XCTAssertFalse(try XCTUnwrap(afterThird).isRead)
        }

        func test_setRead_isNoOpForUnknownId() async throws {
            let repo = self.makeRepo()

            // Must not throw even when no record exists (e.g. after a
            // logout race).
            try await repo.setRead(true, forId: "missing", orgId: "dev")

            let all = try await repo.all(forOrgId: "dev")
            XCTAssertTrue(all.isEmpty)
        }

        // MARK: - Tenant isolation

        func test_all_isTenantIsolated() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.message(id: "shared", orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.message(id: "shared", orgId: "nord"))

            let dev = try await repo.all(forOrgId: "dev")
            let nord = try await repo.all(forOrgId: "nord")

            XCTAssertEqual(dev.count, 1)
            XCTAssertEqual(nord.count, 1)
            XCTAssertEqual(dev.first?.orgId, "dev")
            XCTAssertEqual(nord.first?.orgId, "nord")
        }

        func test_setRead_doesNotLeakAcrossTenants() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.message(id: "shared", orgId: "dev", isRead: false))
            try await repo.upsert(PersistenceTestFixtures.message(id: "shared", orgId: "nord", isRead: false))

            try await repo.setRead(true, forId: "shared", orgId: "dev")

            let devMsg = try await repo.find(id: "shared", orgId: "dev")
            let nordMsg = try await repo.find(id: "shared", orgId: "nord")
            XCTAssertTrue(try XCTUnwrap(devMsg).isRead)
            XCTAssertFalse(try XCTUnwrap(nordMsg).isRead, "setRead must not affect other tenants")
        }

        func test_deleteAll_isTenantScoped() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.message(id: "m1", orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.message(id: "m2", orgId: "nord"))

            try await repo.deleteAll(forOrgId: "dev")

            let result1 = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(result1.count, 0)
            let result2 = try await repo.all(forOrgId: "nord")
            XCTAssertEqual(result2.count, 1)
        }

        // MARK: - Body is never persisted (privacy)

        /// Even when the upserted domain message carries a (sanitized) body,
        /// the local store must drop it – only metadata is cached. The body
        /// is fetched live from Stud.IP on open. Guards against body
        /// columns in the message cache.
        func test_doesNotPersistBody() async throws {
            let repo = self.makeRepo()
            let resource = MessageResource(
                id: "body-1",
                subject: "Test",
                message: "<p>vertraulicher Inhalt</p>",
                isRead: false,
                mkdate: Date(timeIntervalSince1970: 1_700_000_000),
                senderId: "u-1"
            )
            let msg = Message.from(resource: resource, orgId: "dev")
            XCTAssertFalse(msg.bodyPlain.isEmpty, "precondition: domain message has a body")
            try await repo.upsert(msg)

            let loaded = try await repo.find(id: "body-1", orgId: "dev")
            let unwrapped = try XCTUnwrap(loaded)
            XCTAssertEqual(unwrapped.bodyHtml, "", "body must not be persisted")
            XCTAssertEqual(unwrapped.bodyPlain, "", "body must not be persisted")
            XCTAssertEqual(unwrapped.subject, "Test", "metadata is still cached")
        }
    }

#endif
