//
// CoreDataCourseRepositoryTests.swift
// StudIpPlatform / Tests / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Tests against the Core Data implementation of the
// CourseRepository protocol (schema v2, entity `CDCourse`).
//
// iOS-only gate (Core Data in SPM does not currently run stably on
// macOS).
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataCourseRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataCourseRepository {
            let controller = PersistenceController(inMemory: true)
            return CoreDataCourseRepository(controller: controller)
        }

        // MARK: - Lookup

        func test_find_returnsNilForUnknownId() async throws {
            let repo = self.makeRepo()

            let found = try await repo.find(id: "missing", orgId: "dev")

            XCTAssertNil(found)
        }

        func test_upsert_thenFind_roundtrip() async throws {
            let repo = self.makeRepo()
            let course = PersistenceTestFixtures.course(
                id: "c1",
                title: "Diskrete Mathematik I",
                subtitle: "Methoden",
                number: "INF26.042",
                colorGroup: 5
            )

            try await repo.upsert(course)
            let loaded = try await repo.find(id: "c1", orgId: "dev")

            let unwrapped = try XCTUnwrap(loaded)
            XCTAssertEqual(unwrapped.title, "Diskrete Mathematik I")
            XCTAssertEqual(unwrapped.subtitle, "Methoden")
            XCTAssertEqual(unwrapped.number, "INF26.042")
            XCTAssertEqual(unwrapped.colorGroup, 5)
        }

        /// The picture is stored, and removing it in Stud.IP removes it here.
        func test_upsert_storesAndClearsThePicture() async throws {
            let repo = self.makeRepo()
            let picture = try XCTUnwrap(URL(string: "https://studip.example/pictures/course/c1_medium.webp"))

            try await repo.upsert(Course(id: "c1", orgId: "dev", title: "Analysis", avatarURL: picture))
            let stored = try await repo.find(id: "c1", orgId: "dev")
            XCTAssertEqual(stored?.avatarURL, picture)

            try await repo.upsert(Course(id: "c1", orgId: "dev", title: "Analysis"))
            let cleared = try await repo.find(id: "c1", orgId: "dev")
            XCTAssertNotNil(cleared)
            XCTAssertNil(cleared?.avatarURL)
        }

        func test_upsert_replacesExisting() async throws {
            let repo = self.makeRepo()
            let initial = PersistenceTestFixtures.course(id: "c1", title: "Alt")
            let updated = PersistenceTestFixtures.course(id: "c1", title: "Neu")

            try await repo.upsert(initial)
            try await repo.upsert(updated)

            let all = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(all.count, 1)
            XCTAssertEqual(all.first?.title, "Neu")
        }

        // MARK: - Sorting

        func test_all_returnsAlphabeticallyByTitle() async throws {
            let repo = self.makeRepo()
            let later = PersistenceTestFixtures.course(id: "z", title: "Zyklische Gruppen")
            let middle = PersistenceTestFixtures.course(id: "m", title: "Mathematik")
            let earlier = PersistenceTestFixtures.course(id: "a", title: "Analysis I")

            try await repo.upsertAll([later, earlier, middle])
            let all = try await repo.all(forOrgId: "dev")

            XCTAssertEqual(all.map(\.title), ["Analysis I", "Mathematik", "Zyklische Gruppen"])
        }

        func test_forSemester_filtersBySemesterMembership() async throws {
            let repo = self.makeRepo()
            let ss26 = PersistenceTestFixtures.course(
                id: "c1",
                semesterId: "ss26",
                title: "SS-Kurs"
            )
            let ws26 = PersistenceTestFixtures.course(
                id: "c2",
                semesterId: "ws26",
                title: "WS-Kurs"
            )

            try await repo.replaceAllForSemester("ss26", orgId: "dev", with: [ss26])
            try await repo.replaceAllForSemester("ws26", orgId: "dev", with: [ws26])

            let onlyCurrent = try await repo.forSemester("ss26", orgId: "dev")

            XCTAssertEqual(onlyCurrent.map(\.id), ["c1"])
        }

        func test_forSemester_unlimitedCourseStaysInEverySyncedSemester() async throws {
            // Stud.IP lists an unlimited course (or a study group) for every
            // semester; the semester synced last must not take it away from
            // the others.
            let repo = self.makeRepo()
            let unlimited = PersistenceTestFixtures.course(id: "u1", title: "Unbegrenzt")

            try await repo.replaceAllForSemester("ss26", orgId: "dev", with: [unlimited])
            try await repo.replaceAllForSemester("ws25", orgId: "dev", with: [unlimited])

            let summer = try await repo.forSemester("ss26", orgId: "dev")
            let winter = try await repo.forSemester("ws25", orgId: "dev")
            XCTAssertEqual(summer.map(\.id), ["u1"])
            XCTAssertEqual(winter.map(\.id), ["u1"])
        }

        func test_forSemester_upsertAloneAddsNoMembership() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.course(id: "c1", semesterId: "ss26", title: "Detail"))

            let courses = try await repo.forSemester("ss26", orgId: "dev")

            XCTAssertTrue(courses.isEmpty)
        }

        func test_replaceAllForSemester_deletesCourseListedNowhereElse() async throws {
            let repo = self.makeRepo()
            let keep = PersistenceTestFixtures.course(id: "c1", title: "Bleibt")
            let drop = PersistenceTestFixtures.course(id: "c2", title: "Fällt weg")

            try await repo.replaceAllForSemester("ss26", orgId: "dev", with: [keep, drop])
            try await repo.replaceAllForSemester("ss26", orgId: "dev", with: [keep])

            let dropped = try await repo.find(id: "c2", orgId: "dev")
            let kept = try await repo.forSemester("ss26", orgId: "dev")
            XCTAssertNil(dropped)
            XCTAssertEqual(kept.map(\.id), ["c1"])
        }

        func test_replaceAllForSemester_keepsCourseStillListedInAnotherSemester() async throws {
            let repo = self.makeRepo()
            let course = PersistenceTestFixtures.course(id: "c1", title: "Zwei Semester")

            try await repo.replaceAllForSemester("ss26", orgId: "dev", with: [course])
            try await repo.replaceAllForSemester("ws25", orgId: "dev", with: [course])
            try await repo.replaceAllForSemester("ss26", orgId: "dev", with: [])

            let summer = try await repo.forSemester("ss26", orgId: "dev")
            let winter = try await repo.forSemester("ws25", orgId: "dev")
            XCTAssertTrue(summer.isEmpty)
            XCTAssertEqual(winter.map(\.id), ["c1"])
        }

        func test_upsert_roundtripsStudyGroupFlag() async throws {
            let repo = self.makeRepo()
            let group = Course(id: "sg1", orgId: "dev", title: "Lerngruppe", isStudyGroup: true)

            try await repo.upsert(group)

            let found = try await repo.find(id: "sg1", orgId: "dev")
            XCTAssertEqual(found?.isStudyGroup, true)
        }

        // MARK: - Color update

        func test_updateColorGroup_setsValueWithoutTouchingOtherFields() async throws {
            let repo = self.makeRepo()
            let course = PersistenceTestFixtures.course(
                id: "c1",
                title: "Original",
                subtitle: "Original-Untertitel",
                colorGroup: 0
            )
            try await repo.upsert(course)

            try await repo.updateColorGroup(5, id: "c1", orgId: "dev")

            let loaded = try await repo.find(id: "c1", orgId: "dev")
            XCTAssertEqual(loaded?.colorGroup, 5)
            XCTAssertEqual(loaded?.title, "Original")
            XCTAssertEqual(loaded?.subtitle, "Original-Untertitel")
        }

        func test_updateColorGroup_ignoresOutOfRange() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.course(id: "c1", colorGroup: 4))

            try await repo.updateColorGroup(99, id: "c1", orgId: "dev")
            try await repo.updateColorGroup(-3, id: "c1", orgId: "dev")

            let loaded = try await repo.find(id: "c1", orgId: "dev")
            XCTAssertEqual(loaded?.colorGroup, 4, "Values Stud.IP has no colour for leave the stored group alone")
        }

        // MARK: - Colour group survives course refreshes

        func test_unknownColorGroup_roundtripsAsNil() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.course(id: "c1", colorGroup: nil))

            let loaded = try await repo.find(id: "c1", orgId: "dev")
            XCTAssertNil(loaded?.colorGroup)
        }

        func test_colorGroupZero_roundtripsAsZero() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.course(id: "c1", colorGroup: 0))

            let loaded = try await repo.find(id: "c1", orgId: "dev")
            XCTAssertEqual(loaded?.colorGroup, 0)
        }

        func test_upsert_withUnknownColorGroup_keepsStoredGroup() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.course(id: "c1", title: "Alt", colorGroup: 6))

            try await repo.upsert(PersistenceTestFixtures.course(id: "c1", title: "Neu", colorGroup: nil))

            let loaded = try await repo.find(id: "c1", orgId: "dev")
            XCTAssertEqual(loaded?.title, "Neu")
            XCTAssertEqual(loaded?.colorGroup, 6)
        }

        func test_replaceAllForSemester_keepsKnownColorGroups() async throws {
            let repo = self.makeRepo()
            try await repo.replaceAllForSemester("ws26", orgId: "dev", with: [
                PersistenceTestFixtures.course(id: "c1", semesterId: "ws26", colorGroup: 3),
                PersistenceTestFixtures.course(id: "c2", semesterId: "ws26", colorGroup: 0)
            ])

            // A course refresh carries no colour information.
            try await repo.replaceAllForSemester("ws26", orgId: "dev", with: [
                PersistenceTestFixtures.course(id: "c1", semesterId: "ws26"),
                PersistenceTestFixtures.course(id: "c2", semesterId: "ws26"),
                PersistenceTestFixtures.course(id: "c3", semesterId: "ws26")
            ])

            let byId = try await Dictionary(
                uniqueKeysWithValues: repo.all(forOrgId: "dev").map { ($0.id, $0.colorGroup) }
            )
            XCTAssertEqual(byId["c1"], .some(3))
            XCTAssertEqual(byId["c2"], .some(0))
            XCTAssertEqual(byId["c3"], .some(nil))
        }

        func test_updateColorGroup_isNoOpForUnknownCourse() async throws {
            // The color sync pass can arrive before the course sync pass –
            // in which case no course record exists yet. Idempotent: no error,
            // on the next pass it goes through.
            let repo = self.makeRepo()

            try await repo.updateColorGroup(5, id: "missing", orgId: "dev")

            let all = try await repo.all(forOrgId: "dev")
            XCTAssertTrue(all.isEmpty)
        }

        // MARK: - Tenant isolation

        func test_orgIsolation_doesNotLeakAcrossTenants() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.course(id: "c1", orgId: "dev", title: "Demo"),
                PersistenceTestFixtures.course(id: "c1", orgId: "nord", title: "NORD")
            ])

            let dev = try await repo.all(forOrgId: "dev")
            let nord = try await repo.all(forOrgId: "nord")

            XCTAssertEqual(dev.map(\.title), ["Demo"])
            XCTAssertEqual(nord.map(\.title), ["NORD"])
        }

        func test_deleteAll_onlyAffectsTargetOrg() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.course(id: "c1", orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.course(id: "c1", orgId: "nord"))

            try await repo.deleteAll(forOrgId: "dev")

            let dev = try await repo.all(forOrgId: "dev")
            let nord = try await repo.all(forOrgId: "nord")
            XCTAssertTrue(dev.isEmpty)
            XCTAssertEqual(nord.count, 1)
        }
    }

#endif
