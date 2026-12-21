//
// CoreDataUserProfileRepositoryTests.swift
// StudIpPlatform / Tests / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Tests against the Core Data implementation of the
// UserProfileRepository protocol (schema v2, entity `CDUserProfile`).
//
// iOS-only gate analogous to the other Core Data tests.
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataUserProfileRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataUserProfileRepository {
            let controller = PersistenceController(inMemory: true)
            return CoreDataUserProfileRepository(controller: controller)
        }

        func test_find_returnsNilForUnknownOrg() async throws {
            let repo = self.makeRepo()
            let found = try await repo.find(forOrgId: "missing")
            XCTAssertNil(found)
        }

        func test_upsert_thenFind_roundtrip() async throws {
            let repo = self.makeRepo()
            let profile = PersistenceTestFixtures.userProfile(role: .dozent)

            try await repo.upsert(profile)
            let loaded = try await repo.find(forOrgId: "dev")

            let unwrapped = try XCTUnwrap(loaded)
            XCTAssertEqual(unwrapped.id, "deadbeef")
            XCTAssertEqual(unwrapped.username, "dev_student")
            XCTAssertEqual(unwrapped.formattedName, "Max Mustermann")
            XCTAssertEqual(unwrapped.role, .dozent)
            XCTAssertEqual(unwrapped.email, "max@example.com")
        }

        func test_upsert_replacesExisting() async throws {
            let repo = self.makeRepo()
            let initial = PersistenceTestFixtures.userProfile(givenName: "Anna", familyName: "Schulz")
            let updated = PersistenceTestFixtures.userProfile(givenName: "Bernd", familyName: "Meier")

            try await repo.upsert(initial)
            try await repo.upsert(updated)

            let loaded = try await repo.find(forOrgId: "dev")
            XCTAssertEqual(loaded?.givenName, "Bernd")
            XCTAssertEqual(loaded?.familyName, "Meier")
        }

        func test_orgIsolation_doesNotLeakAcrossTenants() async throws {
            let repo = self.makeRepo()
            let dev = PersistenceTestFixtures.userProfile(orgId: "dev", givenName: "Dev", familyName: "User")
            let nord = PersistenceTestFixtures.userProfile(orgId: "nord", givenName: "Nord", familyName: "User")

            try await repo.upsert(dev)
            try await repo.upsert(nord)

            let devLoaded = try await repo.find(forOrgId: "dev")
            let nordLoaded = try await repo.find(forOrgId: "nord")
            XCTAssertEqual(devLoaded?.givenName, "Dev")
            XCTAssertEqual(nordLoaded?.givenName, "Nord")
        }

        func test_delete_onlyAffectsTargetOrg() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.userProfile(orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.userProfile(orgId: "nord"))

            try await repo.delete(forOrgId: "dev")

            let dev = try await repo.find(forOrgId: "dev")
            let nord = try await repo.find(forOrgId: "nord")
            XCTAssertNil(dev)
            XCTAssertNotNil(nord)
        }
    }

#endif
