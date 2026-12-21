//
//  CoreDataEventRepositoryTests.swift
//  StudIpPlatform / Tests / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests against the Core Data implementation of the EventRepository
//  protocol (schema v2, entity `CDEvent`).
//
//  iOS-only gate.
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataEventRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataEventRepository {
            let controller = PersistenceController(inMemory: true)
            return CoreDataEventRepository(controller: controller)
        }

        // MARK: - Lookup

        func test_find_returnsNilForUnknownId() async throws {
            let repo = self.makeRepo()

            let found = try await repo.find(id: "missing", orgId: "dev")

            XCTAssertNil(found)
        }

        func test_upsert_thenFind_roundtrip() async throws {
            let repo = self.makeRepo()
            let event = PersistenceTestFixtures.event(
                id: "e1",
                title: "Vorlesung",
                location: "HS 1",
                categories: ["Vorlesung", "Pflicht"]
            )

            try await repo.upsert(event)
            let loaded = try await repo.find(id: "e1", orgId: "dev")

            let unwrapped = try XCTUnwrap(loaded)
            XCTAssertEqual(unwrapped.id, "e1")
            XCTAssertEqual(unwrapped.title, "Vorlesung")
            XCTAssertEqual(unwrapped.location, "HS 1")
            XCTAssertEqual(unwrapped.categories, ["Vorlesung", "Pflicht"])
        }

        func test_upsert_replacesExisting() async throws {
            let repo = self.makeRepo()
            let initial = PersistenceTestFixtures.event(id: "e1", title: "Alt")
            let updated = PersistenceTestFixtures.event(id: "e1", title: "Neu")

            try await repo.upsert(initial)
            try await repo.upsert(updated)

            let all = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(all.count, 1)
            XCTAssertEqual(all.first?.title, "Neu")
        }

        // MARK: - Sorting

        func test_all_returnsByStartAscending() async throws {
            let repo = self.makeRepo()
            let later = PersistenceTestFixtures.event(
                id: "later",
                start: Date(timeIntervalSince1970: 1_710_000_000),
                end: Date(timeIntervalSince1970: 1_710_003_600)
            )
            let earlier = PersistenceTestFixtures.event(
                id: "earlier",
                start: Date(timeIntervalSince1970: 1_700_000_000),
                end: Date(timeIntervalSince1970: 1_700_003_600)
            )

            try await repo.upsertAll([later, earlier])
            let all = try await repo.all(forOrgId: "dev")

            XCTAssertEqual(all.map(\.id), ["earlier", "later"])
        }

        // MARK: - Range query

        func test_inRange_returnsOverlappingEvents() async throws {
            let repo = self.makeRepo()
            let dayStart = Date(timeIntervalSince1970: 1_700_000_000)
            let dayEnd = Date(timeIntervalSince1970: 1_700_086_399)

            // Before the range
            let before = PersistenceTestFixtures.event(
                id: "before",
                start: dayStart.addingTimeInterval(-7_200),
                end: dayStart.addingTimeInterval(-3_600)
            )
            // Inside the range
            let inside = PersistenceTestFixtures.event(
                id: "inside",
                start: dayStart.addingTimeInterval(3_600),
                end: dayStart.addingTimeInterval(7_200)
            )
            // Overlaps the start
            let crossStart = PersistenceTestFixtures.event(
                id: "cross-start",
                start: dayStart.addingTimeInterval(-1_800),
                end: dayStart.addingTimeInterval(1_800)
            )
            // Overlaps the end
            let crossEnd = PersistenceTestFixtures.event(
                id: "cross-end",
                start: dayEnd.addingTimeInterval(-1_800),
                end: dayEnd.addingTimeInterval(1_800)
            )
            // After the range
            let after = PersistenceTestFixtures.event(
                id: "after",
                start: dayEnd.addingTimeInterval(3_600),
                end: dayEnd.addingTimeInterval(7_200)
            )

            try await repo.upsertAll([before, inside, crossStart, crossEnd, after])
            let result = try await repo.inRange(dayStart ... dayEnd, orgId: "dev")

            XCTAssertEqual(
                Set(result.map(\.id)),
                Set(["inside", "cross-start", "cross-end"])
            )
        }

        // MARK: - Course filter

        func test_forCourse_returnsOnlyThatCourse() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.event(id: "g1"), // global
                PersistenceTestFixtures.event(id: "c1", courseId: "course-1"),
                PersistenceTestFixtures.event(id: "c2", courseId: "course-1"),
                PersistenceTestFixtures.event(id: "x1", courseId: "course-2")
            ])

            let scoped = try await repo.forCourse("course-1", orgId: "dev")

            XCTAssertEqual(Set(scoped.map(\.id)), Set(["c1", "c2"]))
        }

        // MARK: - Tenant isolation

        func test_all_isTenantIsolated() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.event(id: "shared", orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.event(id: "shared", orgId: "nord"))

            let dev = try await repo.all(forOrgId: "dev")
            let nord = try await repo.all(forOrgId: "nord")

            XCTAssertEqual(dev.count, 1)
            XCTAssertEqual(nord.count, 1)
            XCTAssertEqual(dev.first?.orgId, "dev")
            XCTAssertEqual(nord.first?.orgId, "nord")
        }

        func test_deleteAll_isTenantScoped() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.event(id: "e1", orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.event(id: "e2", orgId: "nord"))

            try await repo.deleteAll(forOrgId: "dev")

            let result1 = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(result1.count, 0)
            let result2 = try await repo.all(forOrgId: "nord")
            XCTAssertEqual(result2.count, 1)
        }

        // MARK: - Categories JSON roundtrip

        func test_categories_roundtripPreservesOrder() async throws {
            let repo = self.makeRepo()
            let event = PersistenceTestFixtures.event(
                id: "e",
                categories: ["A", "B", "C"]
            )

            try await repo.upsert(event)
            let loaded = try await repo.find(id: "e", orgId: "dev")

            XCTAssertEqual(loaded?.categories, ["A", "B", "C"])
        }

        func test_cancelledFlag_roundtrips() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.event(id: "cancelled", isCancelled: true))
            try await repo.upsert(PersistenceTestFixtures.event(id: "regular"))

            let cancelled = try await repo.find(id: "cancelled", orgId: "dev")
            let regular = try await repo.find(id: "regular", orgId: "dev")

            XCTAssertEqual(cancelled?.isCancelled, true)
            XCTAssertEqual(regular?.isCancelled, false)
        }
    }

#endif
