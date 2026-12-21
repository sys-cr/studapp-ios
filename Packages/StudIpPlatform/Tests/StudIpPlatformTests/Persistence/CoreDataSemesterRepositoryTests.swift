//
// CoreDataSemesterRepositoryTests.swift
// StudIpPlatform / Tests / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Tests against the Core Data implementation of the
// SemesterRepository protocol (schema v2, entity `CDSemester`).
//
// iOS-only gate analogous to the other Core Data tests.
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataSemesterRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataSemesterRepository {
            let controller = PersistenceController(inMemory: true)
            return CoreDataSemesterRepository(controller: controller)
        }

        // MARK: - Lookup

        func test_find_returnsNilForUnknownId() async throws {
            let repo = self.makeRepo()

            let found = try await repo.find(id: "missing", orgId: "dev")

            XCTAssertNil(found)
        }

        func test_upsert_thenFind_roundtrip() async throws {
            let repo = self.makeRepo()
            let semester = PersistenceTestFixtures.semester(
                id: "ss26",
                title: "Sommersemester 2026 (Demo)",
                token: "SoSe26",
                isCurrent: true
            )

            try await repo.upsert(semester)
            let loaded = try await repo.find(id: "ss26", orgId: "dev")

            let unwrapped = try XCTUnwrap(loaded)
            XCTAssertEqual(unwrapped.id, "ss26")
            XCTAssertEqual(unwrapped.title, "Sommersemester 2026 (Demo)")
            XCTAssertEqual(unwrapped.token, "SoSe26")
            XCTAssertTrue(unwrapped.visible)
            XCTAssertTrue(unwrapped.isCurrent)
        }

        func test_upsert_replacesExisting() async throws {
            let repo = self.makeRepo()
            let initial = PersistenceTestFixtures.semester(id: "ss26", title: "Alt")
            let updated = PersistenceTestFixtures.semester(id: "ss26", title: "Neu")

            try await repo.upsert(initial)
            try await repo.upsert(updated)

            let all = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(all.count, 1)
            XCTAssertEqual(all.first?.title, "Neu")
        }

        // MARK: - Sortierung

        func test_all_returnsByStartAscending() async throws {
            let repo = self.makeRepo()
            let later = PersistenceTestFixtures.semester(
                id: "ss27",
                start: Date(timeIntervalSince1970: 1_810_000_000),
                end: Date(timeIntervalSince1970: 1_820_000_000),
                startOfLectures: Date(timeIntervalSince1970: 1_810_500_000),
                endOfLectures: Date(timeIntervalSince1970: 1_819_500_000)
            )
            let earlier = PersistenceTestFixtures.semester(
                id: "ss25",
                start: Date(timeIntervalSince1970: 1_700_000_000),
                end: Date(timeIntervalSince1970: 1_710_000_000),
                startOfLectures: Date(timeIntervalSince1970: 1_700_500_000),
                endOfLectures: Date(timeIntervalSince1970: 1_709_500_000)
            )
            let middle = PersistenceTestFixtures.semester(
                id: "ss26",
                start: Date(timeIntervalSince1970: 1_775_001_600),
                end: Date(timeIntervalSince1970: 1_790_726_400),
                startOfLectures: Date(timeIntervalSince1970: 1_775_520_000),
                endOfLectures: Date(timeIntervalSince1970: 1_784_419_200)
            )

            try await repo.upsertAll([later, earlier, middle])
            let all = try await repo.all(forOrgId: "dev")

            XCTAssertEqual(all.map(\.id), ["ss25", "ss26", "ss27"])
        }

        // MARK: - Current-Semester

        func test_current_returnsOnlyMarkedSemester() async throws {
            let repo = self.makeRepo()
            let past = PersistenceTestFixtures.semester(id: "ss25", isCurrent: false)
            let active = PersistenceTestFixtures.semester(id: "ss26", isCurrent: true)
            let future = PersistenceTestFixtures.semester(id: "ws26", isCurrent: false)

            try await repo.upsertAll([past, active, future])
            let current = try await repo.current(forOrgId: "dev")

            XCTAssertEqual(current?.id, "ss26")
        }

        func test_current_returnsNilWhenNoneMarked() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.semester(id: "ss25", isCurrent: false))

            let current = try await repo.current(forOrgId: "dev")

            XCTAssertNil(current)
        }

        // MARK: - Tenant-Isolation

        func test_orgIsolation_doesNotLeakAcrossTenants() async throws {
            let repo = self.makeRepo()
            let dev = PersistenceTestFixtures.semester(
                id: "ss26",
                orgId: "dev",
                title: "Demo SS26"
            )
            let nord = PersistenceTestFixtures.semester(
                id: "ss26",
                orgId: "nord",
                title: "NORD SS26"
            )

            try await repo.upsertAll([dev, nord])

            let devOnly = try await repo.all(forOrgId: "dev")
            let nordOnly = try await repo.all(forOrgId: "nord")

            XCTAssertEqual(devOnly.map(\.title), ["Demo SS26"])
            XCTAssertEqual(nordOnly.map(\.title), ["NORD SS26"])
        }

        func test_deleteAll_onlyAffectsTargetOrg() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.semester(id: "ss26", orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.semester(id: "ss26", orgId: "nord"))

            try await repo.deleteAll(forOrgId: "dev")

            let dev = try await repo.all(forOrgId: "dev")
            let nord = try await repo.all(forOrgId: "nord")
            XCTAssertTrue(dev.isEmpty)
            XCTAssertEqual(nord.count, 1)
        }
    }

#endif
