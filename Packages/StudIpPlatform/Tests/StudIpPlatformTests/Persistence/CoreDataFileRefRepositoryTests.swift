//
// CoreDataFileRefRepositoryTests.swift
// StudIpPlatform / Tests / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Tests against the Core Data implementation of the FileRefRepository
// protocol (schema v2, entity `CDFileRef`).
//
// iOS-only gate.
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataFileRefRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataFileRefRepository {
            let controller = PersistenceController(inMemory: true)
            return CoreDataFileRefRepository(controller: controller)
        }

        func test_find_returnsNilForUnknownId() async throws {
            let repo = self.makeRepo()
            let found = try await repo.find(id: "missing", orgId: "dev")
            XCTAssertNil(found)
        }

        func test_upsert_thenFind_roundtrip() async throws {
            let repo = self.makeRepo()
            let fileRef = PersistenceTestFixtures.fileRef(
                id: "fr1",
                folderId: "folder-42",
                name: "Skript.pdf",
                filesize: 1_234_567,
                mimeType: "application/pdf"
            )

            try await repo.upsert(fileRef)
            let loaded = try await repo.find(id: "fr1", orgId: "dev")

            let unwrapped = try XCTUnwrap(loaded)
            XCTAssertEqual(unwrapped.name, "Skript.pdf")
            XCTAssertEqual(unwrapped.folderId, "folder-42")
            XCTAssertEqual(unwrapped.filesize, 1_234_567)
            XCTAssertEqual(unwrapped.mimeType, "application/pdf")
            XCTAssertTrue(unwrapped.isDownloadable)
        }

        func test_forFolder_filtersAndSortsAlphabetically() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.fileRef(id: "z", folderId: "f1", name: "Zeta.pdf"),
                PersistenceTestFixtures.fileRef(id: "a", folderId: "f1", name: "alpha.pdf"),
                PersistenceTestFixtures.fileRef(id: "m", folderId: "f1", name: "Mitte.pdf"),
                PersistenceTestFixtures.fileRef(id: "x", folderId: "other", name: "Andererordner.pdf")
            ])

            let inFolder = try await repo.forFolder("f1", orgId: "dev")

            XCTAssertEqual(inFolder.map(\.id), ["a", "m", "z"])
        }

        func test_orgIsolation() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.fileRef(id: "fr", orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.fileRef(id: "fr", orgId: "nord"))

            try await repo.deleteAll(forOrgId: "dev")

            let result1 = try await repo.find(id: "fr", orgId: "dev")
            XCTAssertNil(result1)
            let result2 = try await repo.find(id: "fr", orgId: "nord")
            XCTAssertNotNil(result2)
        }

        func test_pruneFolder_removesOrphansButKeepsServerSet() async throws {
            // Setup: three FileRefs in "f1", one in "other".
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.fileRef(id: "keep1", folderId: "f1", name: "A.pdf"),
                PersistenceTestFixtures.fileRef(id: "keep2", folderId: "f1", name: "B.pdf"),
                PersistenceTestFixtures.fileRef(id: "orphan", folderId: "f1", name: "C-deleted.pdf"),
                PersistenceTestFixtures.fileRef(id: "x", folderId: "other", name: "Anderer.pdf")
            ])

            // Server sync now only delivers keep1 + keep2 for f1.
            try await repo.pruneFolder(
                "f1",
                orgId: "dev",
                keepingIds: ["keep1", "keep2"]
            )

            // f1: only the two server records.
            let inFolder = try await repo.forFolder("f1", orgId: "dev")
            XCTAssertEqual(inFolder.map(\.id).sorted(), ["keep1", "keep2"])

            // Other folders remain untouched.
            let other = try await repo.forFolder("other", orgId: "dev")
            XCTAssertEqual(other.map(\.id), ["x"])

            // Recently-provided no longer sees the orphan either.
            let recent = try await repo.recentlyProvided(orgId: "dev", limit: 50)
            XCTAssertFalse(recent.contains(where: { $0.id == "orphan" }))
        }

        func test_pruneFolder_emptyKeepSet_dropsAllInFolder() async throws {
            // Edge case: server folder is empty (all files deleted or
            // moved). pruneFolder with an empty set cleans up the folder
            // without touching others.
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.fileRef(id: "g1", folderId: "f1"),
                PersistenceTestFixtures.fileRef(id: "g2", folderId: "f1"),
                PersistenceTestFixtures.fileRef(id: "h1", folderId: "f2")
            ])

            try await repo.pruneFolder("f1", orgId: "dev", keepingIds: [])

            let result3 = try await repo.forFolder("f1", orgId: "dev")
            XCTAssertEqual(result3.count, 0)
            let result4 = try await repo.forFolder("f2", orgId: "dev")
            XCTAssertEqual(result4.map(\.id), ["h1"])
        }

        func test_pruneFolder_orgIsolation() async throws {
            // Tenant isolation – the prune in "dev" must not take
            // records from "nord" with it, even if folderId and id
            // were identical.
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.fileRef(
                id: "shared", orgId: "dev", folderId: "f1"
            ))
            try await repo.upsert(PersistenceTestFixtures.fileRef(
                id: "shared", orgId: "nord", folderId: "f1"
            ))

            try await repo.pruneFolder("f1", orgId: "dev", keepingIds: [])

            let result5 = try await repo.find(id: "shared", orgId: "dev")
            XCTAssertNil(result5)
            let result6 = try await repo.find(id: "shared", orgId: "nord")
            XCTAssertNotNil(result6)
        }

        func test_downloadUrlPersistedAndReadBack() async throws {
            // Security note: the URL can contain pre-signed tokens.
            // It is persisted in the repo (short-lived – overwritten by the
            // server on every FileRef sync). Never log it!
            let repo = self.makeRepo()
            let url = "https://studip.example/sendfile.php/abc?token=signed"
            try await repo.upsert(PersistenceTestFixtures.fileRef(
                id: "fr",
                downloadUrl: url
            ))

            let loaded = try await repo.find(id: "fr", orgId: "dev")

            XCTAssertEqual(loaded?.downloadUrl, url)
        }
    }

#endif
