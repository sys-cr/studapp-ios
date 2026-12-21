//
// CoreDataFileRefRepositoryRecentTests.swift
// StudIpPlatform / Tests / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Tests against the recent-files
// methods of the FileRefRepository protocol (schema v2,
// attributes `ownerId` + `lastOpenedAt`, predicates for
// `recentlyOpened`/`recentlyProvided`/`uploadedByMe`/`personalFiles`).
//
// iOS-only gate similar to the existing persistence tests (`momc`
// compile only happens in the Xcode iOS build).
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataFileRefRepositoryRecentTests: XCTestCase {
        private func makeRepo() -> (CoreDataFileRefRepository, CoreDataFolderRepository) {
            let controller = PersistenceController(inMemory: true)
            return (
                CoreDataFileRefRepository(controller: controller),
                CoreDataFolderRepository(controller: controller)
            )
        }

        // MARK: - markOpened

        func test_markOpened_setsLastOpenedAt_onExistingRecord() async throws {
            let (repo, _) = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.fileRef(id: "fr-1"))

            let before = try await repo.find(id: "fr-1", orgId: "dev")
            XCTAssertNil(before?.lastOpenedAt)

            try await repo.markOpened(id: "fr-1", orgId: "dev")

            let after = try await repo.find(id: "fr-1", orgId: "dev")
            XCTAssertNotNil(after?.lastOpenedAt)
            if let openedAt = after?.lastOpenedAt {
                XCTAssertLessThanOrEqual(
                    abs(openedAt.timeIntervalSinceNow),
                    5,
                    "lastOpenedAt should be recent (within 5 s)."
                )
            }
        }

        func test_markOpened_isNoOp_forUnknownId() async throws {
            let (repo, _) = self.makeRepo()
            // Should not throw, even if the record does not exist.
            try await repo.markOpened(id: "missing", orgId: "dev")
            let found = try await repo.find(id: "missing", orgId: "dev")
            XCTAssertNil(found)
        }

        func test_serverSync_doesNotOverwriteLastOpenedAt() async throws {
            // Server sync delivered FileRef without `lastOpenedAt` (server does
            // not know it – purely local). `apply(_:to:)` must preserve the
            // local stamp, otherwise the "recently opened" signal is lost on
            // the next refresh.
            let (repo, _) = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.fileRef(id: "fr-1"))
            try await repo.markOpened(id: "fr-1", orgId: "dev")

            let stamped = try await repo.find(id: "fr-1", orgId: "dev")
            let originalStamp = try XCTUnwrap(stamped?.lastOpenedAt)

            // Re-sync with the old domain value (lastOpenedAt: nil).
            try await repo.upsert(PersistenceTestFixtures.fileRef(
                id: "fr-1",
                name: "Updated.pdf"
            ))

            let after = try await repo.find(id: "fr-1", orgId: "dev")
            XCTAssertEqual(after?.name, "Updated.pdf")
            XCTAssertEqual(
                after?.lastOpenedAt,
                originalStamp,
                "Server sync must not overwrite local lastOpenedAt stamp."
            )
        }

        // MARK: - recentlyOpened

        func test_recentlyOpened_excludesNeverOpenedRecords() async throws {
            let (repo, _) = self.makeRepo()
            let now = Date()
            try await repo.upsertAll([
                PersistenceTestFixtures.fileRef(id: "opened", lastOpenedAt: now),
                PersistenceTestFixtures.fileRef(id: "neveropened")
            ])

            let recent = try await repo.recentlyOpened(orgId: "dev", limit: 10)

            XCTAssertEqual(recent.map(\.id), ["opened"])
        }

        func test_recentlyOpened_sortsByLastOpenedDescending_andRespectsLimit() async throws {
            let (repo, _) = self.makeRepo()
            let t0 = Date(timeIntervalSince1970: 1_800_000_000)
            let t1 = t0.addingTimeInterval(60)
            let t2 = t0.addingTimeInterval(120)

            try await repo.upsertAll([
                PersistenceTestFixtures.fileRef(id: "oldest", lastOpenedAt: t0),
                PersistenceTestFixtures.fileRef(id: "middle", lastOpenedAt: t1),
                PersistenceTestFixtures.fileRef(id: "newest", lastOpenedAt: t2)
            ])

            let recent = try await repo.recentlyOpened(orgId: "dev", limit: 2)

            XCTAssertEqual(recent.map(\.id), ["newest", "middle"])
        }

        // MARK: - recentlyProvided

        func test_recentlyProvided_sortsByMkdateDescending() async throws {
            let (repo, _) = self.makeRepo()
            let t0 = Date(timeIntervalSince1970: 1_800_000_000)
            let t1 = t0.addingTimeInterval(60)

            try await repo.upsertAll([
                PersistenceTestFixtures.fileRef(id: "old", mkdate: t0),
                PersistenceTestFixtures.fileRef(id: "new", mkdate: t1)
            ])

            let provided = try await repo.recentlyProvided(orgId: "dev", limit: 10)

            XCTAssertEqual(provided.map(\.id), ["new", "old"])
        }

        func test_recentlyProvided_isOrgIsolated() async throws {
            let (repo, _) = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.fileRef(id: "fr-dev", orgId: "dev"),
                PersistenceTestFixtures.fileRef(id: "fr-nord", orgId: "nord")
            ])

            let dev = try await repo.recentlyProvided(orgId: "dev", limit: 10)
            let nord = try await repo.recentlyProvided(orgId: "nord", limit: 10)

            XCTAssertEqual(dev.map(\.id), ["fr-dev"])
            XCTAssertEqual(nord.map(\.id), ["fr-nord"])
        }

        // MARK: - uploadedByMe

        func test_uploadedByMe_filtersByOwnerIdAndSortsByMkdate() async throws {
            let (repo, _) = self.makeRepo()
            let t0 = Date(timeIntervalSince1970: 1_800_000_000)
            let t1 = t0.addingTimeInterval(60)
            try await repo.upsertAll([
                PersistenceTestFixtures.fileRef(id: "mine-old", ownerId: "u1", mkdate: t0),
                PersistenceTestFixtures.fileRef(id: "mine-new", ownerId: "u1", mkdate: t1),
                PersistenceTestFixtures.fileRef(id: "theirs", ownerId: "u2", mkdate: t1),
                PersistenceTestFixtures.fileRef(id: "ownerless")
            ])

            let mine = try await repo.uploadedByMe(userId: "u1", orgId: "dev", limit: 10)

            XCTAssertEqual(mine.map(\.id), ["mine-new", "mine-old"])
        }

        func test_uploadedByMe_returnsEmpty_forUnknownOwner() async throws {
            let (repo, _) = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.fileRef(id: "fr", ownerId: "u1"))

            let mine = try await repo.uploadedByMe(userId: "stranger", orgId: "dev", limit: 10)

            XCTAssertTrue(mine.isEmpty)
        }

        // MARK: - personalFiles

        func test_personalFiles_returnsOnlyFilesInUserRangedFolders() async throws {
            let (repo, folderRepo) = self.makeRepo()

            // Folder setup: one user folder, one course folder.
            try await folderRepo.upsertAll([
                PersistenceTestFixtures.folder(
                    id: "user-root",
                    rangeId: "u1",
                    rangeType: "users",
                    name: "Mein Bereich"
                ),
                PersistenceTestFixtures.folder(
                    id: "course-root",
                    rangeId: "course-1",
                    rangeType: "courses",
                    name: "Vorlesungsmaterial"
                )
            ])
            try await repo.upsertAll([
                PersistenceTestFixtures.fileRef(id: "in-user", folderId: "user-root"),
                PersistenceTestFixtures.fileRef(id: "in-course", folderId: "course-root")
            ])

            let personal = try await repo.personalFiles(userId: "u1", orgId: "dev", limit: 10)

            XCTAssertEqual(personal.map(\.id), ["in-user"])
        }

        func test_personalFiles_returnsEmpty_whenNoPersonalFolderExists() async throws {
            let (repo, folderRepo) = self.makeRepo()
            try await folderRepo.upsert(PersistenceTestFixtures.folder(
                id: "course-root",
                rangeId: "course-1",
                rangeType: "courses"
            ))
            try await repo.upsert(PersistenceTestFixtures.fileRef(
                id: "fr",
                folderId: "course-root"
            ))

            let personal = try await repo.personalFiles(userId: "u1", orgId: "dev", limit: 10)

            XCTAssertTrue(personal.isEmpty)
        }

        // MARK: - ownerId roundtrip

        func test_ownerIdPersistedAndReadBack() async throws {
            let (repo, _) = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.fileRef(id: "fr", ownerId: "u-42"))

            let loaded = try await repo.find(id: "fr", orgId: "dev")

            XCTAssertEqual(loaded?.ownerId, "u-42")
        }
    }

#endif
