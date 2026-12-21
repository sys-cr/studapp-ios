//
//  CoreDataAnnouncementRepositoryTests.swift
//  StudIpPlatform / Tests / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests against the Core Data implementation of the
//  AnnouncementRepository protocol (schema v2).
//
//  iOS-only gate: Core Data in SPM on the macOS host does not
//  currently run stably with our `Bundle.module` path. In the Xcode
//  test plan, these tests are executed on the iOS simulator.
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataAnnouncementRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataAnnouncementRepository {
            let controller = PersistenceController(inMemory: true)
            return CoreDataAnnouncementRepository(controller: controller)
        }

        // MARK: - Lookup

        func test_find_returnsNilForUnknownId() async throws {
            let repo = self.makeRepo()

            let found = try await repo.find(id: "missing", orgId: "dev")

            XCTAssertNil(found)
        }

        func test_upsert_thenFind_roundtrip() async throws {
            let repo = self.makeRepo()
            let announcement = PersistenceTestFixtures.announcement(
                id: "n1",
                topic: "Klausurplan",
                bodyHtml: "<p>OK</p>",
                bodyPlain: "OK"
            )

            try await repo.upsert(announcement)
            let found = try await repo.find(id: "n1", orgId: "dev")

            let unwrapped = try XCTUnwrap(found)
            XCTAssertEqual(unwrapped.id, "n1")
            XCTAssertEqual(unwrapped.topic, "Klausurplan")
            XCTAssertEqual(unwrapped.bodyHtml, "<p>OK</p>")
            XCTAssertEqual(unwrapped.bodyPlain, "OK")
            XCTAssertNil(unwrapped.expire)
        }

        func test_upsert_isIdempotent_replacesExisting() async throws {
            let repo = self.makeRepo()
            let initial = PersistenceTestFixtures.announcement(
                id: "n1", topic: "Alt", bodyHtml: "<p>alt</p>", bodyPlain: "alt"
            )
            let updated = PersistenceTestFixtures.announcement(
                id: "n1", topic: "Neu", bodyHtml: "<p>neu</p>", bodyPlain: "neu"
            )

            try await repo.upsert(initial)
            try await repo.upsert(updated)

            let all = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(all.count, 1, "Upsert on same (id, orgId) replaces, not duplicates")
            XCTAssertEqual(all.first?.topic, "Neu")
            XCTAssertEqual(all.first?.bodyHtml, "<p>neu</p>")
        }

        // MARK: - Bulk

        func test_upsertAll_storesAllAndIsIdempotent() async throws {
            let repo = self.makeRepo()
            let batch = [
                PersistenceTestFixtures.announcement(id: "n1", topic: "A"),
                PersistenceTestFixtures.announcement(id: "n2", topic: "B"),
                PersistenceTestFixtures.announcement(id: "n3", topic: "C")
            ]

            try await repo.upsertAll(batch)
            try await repo.upsertAll(batch) // 2x idempotent

            let all = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(all.count, 3)
            XCTAssertEqual(Set(all.map(\.id)), Set(["n1", "n2", "n3"]))
        }

        // MARK: - Sorting

        func test_all_returnsByChdateDescending() async throws {
            let repo = self.makeRepo()
            let older = PersistenceTestFixtures.announcement(
                id: "old",
                topic: "Old",
                chdate: Date(timeIntervalSince1970: 1_700_000_000)
            )
            let newer = PersistenceTestFixtures.announcement(
                id: "new",
                topic: "New",
                chdate: Date(timeIntervalSince1970: 1_710_000_000)
            )

            try await repo.upsertAll([older, newer])
            let all = try await repo.all(forOrgId: "dev")

            XCTAssertEqual(all.map(\.id), ["new", "old"])
        }

        // MARK: - Seminar filter

        func test_forSeminar_returnsOnlyThatCourse() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.announcement(id: "g1"), // global
                PersistenceTestFixtures.announcement(id: "c1", seminarId: "course-1"),
                PersistenceTestFixtures.announcement(id: "c2", seminarId: "course-1"),
                PersistenceTestFixtures.announcement(id: "x1", seminarId: "course-2")
            ])

            let scoped = try await repo.forSeminar("course-1", orgId: "dev")

            XCTAssertEqual(Set(scoped.map(\.id)), Set(["c1", "c2"]))
        }

        // MARK: - Several courses

        /// A news item published in two courses is found under both, and a
        /// later partial write without a course (user feed) keeps them.
        func test_forSeminar_findsNewsAssignedToSeveralCourses_andNilDoesNotErase() async throws {
            let repo = self.makeRepo()
            let shared = PersistenceTestFixtures.announcement(id: "shared", seminarId: "course-1")
            try await repo.upsertAll([
                shared.mergingAssignments(of: PersistenceTestFixtures.announcement(id: "shared", seminarId: "course-2"))
            ])
            try await repo.upsert(PersistenceTestFixtures.announcement(id: "shared"))

            let first = try await repo.forSeminar("course-1", orgId: "dev")
            let second = try await repo.forSeminar("course-2", orgId: "dev")
            let stored = try await repo.find(id: "shared", orgId: "dev")

            XCTAssertEqual(first.map(\.id), ["shared"])
            XCTAssertEqual(second.map(\.id), ["shared"])
            XCTAssertEqual(stored?.seminarId, "course-1")
            XCTAssertEqual(stored?.courseIds, ["course-1", "course-2"])
        }

        /// A course id that merely contains another one does not match it.
        func test_forSeminar_doesNotMatchPartialCourseIds() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.announcement(id: "n", seminarId: "course-10"))

            let scoped = try await repo.forSeminar("course-1", orgId: "dev")

            XCTAssertTrue(scoped.isEmpty)
        }

        /// A complete fetch replaces the assignments: a course the news was
        /// taken out of no longer lists it.
        func test_reconcileAll_replacesCourseAssignments() async throws {
            let repo = self.makeRepo()
            let both = PersistenceTestFixtures.announcement(id: "n", seminarId: "course-1")
                .mergingAssignments(of: PersistenceTestFixtures.announcement(id: "n", seminarId: "course-2"))
            try await repo.upsert(both)

            try await repo.reconcileAll(
                [PersistenceTestFixtures.announcement(id: "n", seminarId: "course-2")],
                orgId: "dev"
            )

            let dropped = try await repo.forSeminar("course-1", orgId: "dev")
            XCTAssertTrue(dropped.isEmpty)
        }

        // MARK: - Tenant isolation

        func test_all_isTenantIsolated() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.announcement(
                id: "shared", orgId: "dev"
            ))
            try await repo.upsert(PersistenceTestFixtures.announcement(
                id: "shared", orgId: "nord"
            ))

            let dev = try await repo.all(forOrgId: "dev")
            let nord = try await repo.all(forOrgId: "nord")

            XCTAssertEqual(dev.count, 1)
            XCTAssertEqual(nord.count, 1)
            XCTAssertEqual(dev.first?.orgId, "dev")
            XCTAssertEqual(nord.first?.orgId, "nord")
        }

        func test_deleteAll_isTenantScoped() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.announcement(id: "n1", orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.announcement(id: "n2", orgId: "nord"))

            try await repo.deleteAll(forOrgId: "dev")

            let dev = try await repo.all(forOrgId: "dev")
            let nord = try await repo.all(forOrgId: "nord")
            XCTAssertEqual(dev.count, 0)
            XCTAssertEqual(nord.count, 1, "Other tenants remain untouched")
        }

        func test_delete_removesOnlyThatRowOfThatTenant() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.announcement(id: "n1", orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.announcement(id: "n2", orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.announcement(id: "n1", orgId: "nord"))

            try await repo.delete(id: "n1", orgId: "dev")
            try await repo.delete(id: "missing", orgId: "dev")

            let dev = try await repo.all(forOrgId: "dev").map(\.id)
            let nord = try await repo.all(forOrgId: "nord").map(\.id)
            XCTAssertEqual(dev, ["n2"])
            XCTAssertEqual(nord, ["n1"], "the same id of another tenant stays")
        }

        // MARK: - XSS persistence smoke

        /// Smoke test: an already-sanitized body stays unchanged through roundtrip.
        /// The actual sanitization happens before the repo call in
        /// `Announcement.from(resource:orgId:seminarId:)`; this test only ensures
        /// that the repo returns the sanitized state again.
        func test_persists_sanitizedHtml_unchanged() async throws {
            let repo = self.makeRepo()
            let resource = AnnouncementResource(
                id: "xss-1",
                topic: "Test",
                body: "<p>safe</p><script>alert(1)</script>",
                mkdate: Date(timeIntervalSince1970: 1_700_000_000),
                chdate: Date(timeIntervalSince1970: 1_700_000_000),
                expire: nil
            )
            let announcement = Announcement.from(resource: resource, orgId: "dev")
            try await repo.upsert(announcement)

            let loaded = try await repo.find(id: "xss-1", orgId: "dev")
            let unwrapped = try XCTUnwrap(loaded)
            XCTAssertFalse(unwrapped.bodyHtml.lowercased().contains("script"))
            XCTAssertFalse(unwrapped.bodyHtml.contains("alert"))
            XCTAssertTrue(unwrapped.bodyHtml.contains("<p>safe</p>"))
        }
    }

#endif
