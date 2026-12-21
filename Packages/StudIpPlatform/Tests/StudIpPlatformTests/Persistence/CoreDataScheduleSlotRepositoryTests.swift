//
// CoreDataScheduleSlotRepositoryTests.swift
// StudIpPlatform / Tests / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// / Block H-1b – Tests against the Core Data implementation of the
// ScheduleSlotRepository protocol (schema v3, entity `CDScheduleSlot`).
//
// iOS-only gate like the other Core Data tests: Core Data in SPM on the macOS host
// does not currently run stably with our `Bundle.module` path. In the Xcode
// test plan, these tests are executed on the iOS simulator.
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataScheduleSlotRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataScheduleSlotRepository {
            let controller = PersistenceController(inMemory: true)
            return CoreDataScheduleSlotRepository(controller: controller)
        }

        // MARK: - Lookup

        func test_find_returnsNilForUnknownId() async throws {
            let repo = self.makeRepo()

            let found = try await repo.find(id: "missing", orgId: "dev")

            XCTAssertNil(found)
        }

        func test_personalSlot_upsert_thenFind_roundtrip() async throws {
            let repo = self.makeRepo()
            let slot = try PersistenceTestFixtures.personalSlot(
                id: "se-1",
                title: "Selbststudium",
                weekday: 3,
                start: XCTUnwrap(TimeOfDay(hour: 14, minute: 0)),
                end: XCTUnwrap(TimeOfDay(hour: 15, minute: 30)),
                colorHex: "FF8800"
            )

            try await repo.upsert(slot)
            let found = try await repo.find(id: "se-1", orgId: "dev")

            let unwrapped = try XCTUnwrap(found)
            XCTAssertEqual(unwrapped.id, "se-1")
            XCTAssertEqual(unwrapped.origin, .personal)
            XCTAssertEqual(unwrapped.title, "Selbststudium")
            XCTAssertEqual(unwrapped.weekday, 3)
            XCTAssertEqual(unwrapped.start, TimeOfDay(hour: 14, minute: 0))
            XCTAssertEqual(unwrapped.end, TimeOfDay(hour: 15, minute: 30))
            XCTAssertNil(unwrapped.recurrence)
            XCTAssertTrue(unwrapped.locations.isEmpty)
            XCTAssertEqual(unwrapped.colorHex, "FF8800")
        }

        func test_courseSlot_upsert_thenFind_roundtrip_preservesOriginAndRecurrence() async throws {
            let repo = self.makeRepo()
            let recurrence = PersistenceTestFixtures.defaultRecurrence(
                exdates: [Date(timeIntervalSince1970: 1_746_777_600)] // 2025-05-09
            )
            let slot = PersistenceTestFixtures.courseSlot(
                id: "scd-42",
                courseId: "course-7",
                title: "Analysis I",
                weekday: 1,
                recurrence: recurrence,
                locations: ["Audimax", "Hörsaal 3"]
            )

            try await repo.upsert(slot)
            let found = try await repo.find(id: "scd-42", orgId: "dev")

            let unwrapped = try XCTUnwrap(found)
            XCTAssertEqual(unwrapped.origin.courseId, "course-7")
            XCTAssertTrue(unwrapped.origin.isCourse)
            XCTAssertEqual(unwrapped.locations, ["Audimax", "Hörsaal 3"])
            XCTAssertEqual(unwrapped.recurrence?.interval, 1)
            XCTAssertEqual(unwrapped.recurrence?.exdates.count, 1)
        }

        func test_upsert_isIdempotent_replacesExisting() async throws {
            let repo = self.makeRepo()
            let initial = PersistenceTestFixtures.personalSlot(
                id: "se-1",
                title: "Alt"
            )
            let updated = PersistenceTestFixtures.personalSlot(
                id: "se-1",
                title: "Neu",
                weekday: 4 // different weekday
            )

            try await repo.upsert(initial)
            try await repo.upsert(updated)

            let all = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(all.count, 1, "Upsert on same (id, orgId) replaces, not duplicates")
            XCTAssertEqual(all.first?.title, "Neu")
            XCTAssertEqual(all.first?.weekday, 4)
        }

        // MARK: - Bulk

        func test_upsertAll_storesAllAndIsIdempotent() async throws {
            let repo = self.makeRepo()
            let batch = [
                PersistenceTestFixtures.personalSlot(id: "s1", weekday: 1),
                PersistenceTestFixtures.personalSlot(id: "s2", weekday: 2),
                PersistenceTestFixtures.personalSlot(id: "s3", weekday: 3)
            ]

            try await repo.upsertAll(batch)
            try await repo.upsertAll(batch) // 2x idempotent

            let all = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(all.count, 3)
            XCTAssertEqual(Set(all.map(\.id)), Set(["s1", "s2", "s3"]))
        }

        // MARK: - replaceAll (Reconcile)

        func test_replaceAll_deletesStaleAndKeepsFresh() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.personalSlot(id: "old1"),
                PersistenceTestFixtures.personalSlot(id: "old2"),
                PersistenceTestFixtures.personalSlot(id: "kept")
            ])

            try await repo.replaceAll(forOrgId: "dev", with: [
                PersistenceTestFixtures.personalSlot(id: "kept", title: "Updated"),
                PersistenceTestFixtures.personalSlot(id: "fresh1"),
                PersistenceTestFixtures.personalSlot(id: "fresh2")
            ])

            let all = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(Set(all.map(\.id)), Set(["kept", "fresh1", "fresh2"]))
            XCTAssertEqual(all.first(where: { $0.id == "kept" })?.title, "Updated")
        }

        // MARK: - Sorting (weekday → start time)

        func test_all_sortedByWeekdayThenStart() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.personalSlot(
                    id: "mo-late",
                    weekday: 1,
                    start: XCTUnwrap(TimeOfDay(hour: 14, minute: 0)),
                    end: XCTUnwrap(TimeOfDay(hour: 15, minute: 30))
                ),
                PersistenceTestFixtures.personalSlot(
                    id: "tu-mid",
                    weekday: 2,
                    start: XCTUnwrap(TimeOfDay(hour: 10, minute: 15)),
                    end: XCTUnwrap(TimeOfDay(hour: 11, minute: 45))
                ),
                PersistenceTestFixtures.personalSlot(
                    id: "mo-early",
                    weekday: 1,
                    start: XCTUnwrap(TimeOfDay(hour: 8, minute: 15)),
                    end: XCTUnwrap(TimeOfDay(hour: 9, minute: 45))
                )
            ])

            let all = try await repo.all(forOrgId: "dev")

            XCTAssertEqual(all.map(\.id), ["mo-early", "mo-late", "tu-mid"])
        }

        // MARK: - Weekday filter

        func test_forWeekday_returnsOnlyThatDay() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.personalSlot(id: "mo", weekday: 1),
                PersistenceTestFixtures.personalSlot(id: "tu", weekday: 2),
                PersistenceTestFixtures.personalSlot(id: "we", weekday: 3),
                PersistenceTestFixtures.personalSlot(id: "tu2", weekday: 2)
            ])

            let tuesday = try await repo.forWeekday(2, orgId: "dev")

            XCTAssertEqual(Set(tuesday.map(\.id)), Set(["tu", "tu2"]))
        }

        // MARK: - Course filter

        func test_forCourse_returnsOnlyCourseBoundSlots() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.courseSlot(id: "c1-mo", courseId: "course-1", weekday: 1),
                PersistenceTestFixtures.courseSlot(id: "c1-we", courseId: "course-1", weekday: 3),
                PersistenceTestFixtures.courseSlot(id: "c2-mo", courseId: "course-2", weekday: 1),
                PersistenceTestFixtures.personalSlot(id: "p1", weekday: 1)
            ])

            let course1 = try await repo.forCourse("course-1", orgId: "dev")

            XCTAssertEqual(Set(course1.map(\.id)), Set(["c1-mo", "c1-we"]))
            XCTAssertFalse(course1.contains(where: { $0.origin == .personal }))
        }

        // MARK: - Tenant isolation

        func test_all_isTenantIsolated() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.personalSlot(
                id: "shared", orgId: "dev"
            ))
            try await repo.upsert(PersistenceTestFixtures.personalSlot(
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
            try await repo.upsert(PersistenceTestFixtures.personalSlot(id: "d", orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.personalSlot(id: "l", orgId: "nord"))

            try await repo.deleteAll(forOrgId: "dev")

            let dev = try await repo.all(forOrgId: "dev")
            let nord = try await repo.all(forOrgId: "nord")
            XCTAssertEqual(dev.count, 0)
            XCTAssertEqual(nord.count, 1, "Other tenants remain untouched")
        }
    }

#endif
