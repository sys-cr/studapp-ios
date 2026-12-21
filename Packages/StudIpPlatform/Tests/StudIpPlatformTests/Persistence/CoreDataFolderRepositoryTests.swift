//
// CoreDataFolderRepositoryTests.swift
// StudIpPlatform / Tests / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Tests against the Core Data implementation of the FolderRepository
// protocol (schema v2, entity `CDFolder`).
//
// iOS-only gate.
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataFolderRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataFolderRepository {
            let controller = PersistenceController(inMemory: true)
            return CoreDataFolderRepository(controller: controller)
        }

        func test_find_returnsNilForUnknownId() async throws {
            let repo = self.makeRepo()
            let found = try await repo.find(id: "missing", orgId: "dev")
            XCTAssertNil(found)
        }

        func test_upsert_thenFind_roundtrip() async throws {
            let repo = self.makeRepo()
            let folder = PersistenceTestFixtures.folder(
                id: "f1",
                parentId: nil,
                rangeId: "course-42",
                name: "Skripte"
            )

            try await repo.upsert(folder)
            let loaded = try await repo.find(id: "f1", orgId: "dev")

            let unwrapped = try XCTUnwrap(loaded)
            XCTAssertEqual(unwrapped.name, "Skripte")
            XCTAssertEqual(unwrapped.rangeId, "course-42")
            XCTAssertNil(unwrapped.parentId)
        }

        func test_children_filtersByParentId() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.folder(id: "root", parentId: nil),
                PersistenceTestFixtures.folder(id: "child-1", parentId: "root", name: "Foo"),
                PersistenceTestFixtures.folder(id: "child-2", parentId: "root", name: "Bar"),
                PersistenceTestFixtures.folder(id: "elsewhere", parentId: "other-root")
            ])

            let kids = try await repo.children(ofParent: "root", orgId: "dev")

            // Sorted locale-insensitive case-insensitive → "Bar" before "Foo".
            XCTAssertEqual(kids.map(\.id), ["child-2", "child-1"])
        }

        func test_roots_filtersByRangeIdAndNullParent() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.folder(
                    id: "course-root",
                    parentId: nil,
                    rangeId: "course-42"
                ),
                PersistenceTestFixtures.folder(
                    id: "course-sub",
                    parentId: "course-root",
                    rangeId: "course-42"
                ),
                PersistenceTestFixtures.folder(
                    id: "other-course-root",
                    parentId: nil,
                    rangeId: "course-other"
                )
            ])

            let roots = try await repo.roots(forRangeId: "course-42", orgId: "dev")

            XCTAssertEqual(roots.map(\.id), ["course-root"])
        }

        /// Folders of the course missing from the server list go; other
        /// courses and orgs stay untouched.
        func test_pruneRange_deletesMissingFoldersOfThatCourseOnly() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                PersistenceTestFixtures.folder(id: "kept", rangeId: "course-42"),
                PersistenceTestFixtures.folder(id: "deleted", rangeId: "course-42"),
                PersistenceTestFixtures.folder(id: "other-course", rangeId: "course-other")
            ])
            try await repo.upsert(PersistenceTestFixtures.folder(id: "deleted", orgId: "nord", rangeId: "course-42"))

            let removed = try await repo.pruneRange("course-42", orgId: "dev", keepingIds: ["kept"])

            XCTAssertEqual(removed, ["deleted"])
            let gone = try await repo.find(id: "deleted", orgId: "dev")
            let kept = try await repo.find(id: "kept", orgId: "dev")
            let otherCourse = try await repo.find(id: "other-course", orgId: "dev")
            let otherOrg = try await repo.find(id: "deleted", orgId: "nord")
            XCTAssertNil(gone)
            XCTAssertNotNil(kept)
            XCTAssertNotNil(otherCourse)
            XCTAssertNotNil(otherOrg)
        }

        func test_orgIsolation() async throws {
            let repo = self.makeRepo()
            try await repo.upsert(PersistenceTestFixtures.folder(id: "f", orgId: "dev"))
            try await repo.upsert(PersistenceTestFixtures.folder(id: "f", orgId: "nord"))

            let dev = try await repo.find(id: "f", orgId: "dev")
            let nord = try await repo.find(id: "f", orgId: "nord")
            XCTAssertNotNil(dev)
            XCTAssertNotNil(nord)

            try await repo.deleteAll(forOrgId: "dev")

            let result1 = try await repo.find(id: "f", orgId: "dev")
            XCTAssertNil(result1)
            let result2 = try await repo.find(id: "f", orgId: "nord")
            XCTAssertNotNil(result2)
        }

        func test_pathTraversalSanitizationStaysWhenPersisted() async throws {
            // Security regression test: path traversal is filtered in
            // `Folder.from(...)`; after a roundtrip through Core Data,
            // the name is still clean.
            let resource = FolderResource(
                id: "evil",
                folderType: "StandardFolder",
                name: "../../etc/passwd",
                mkdate: Date(timeIntervalSince1970: 1_700_000_000),
                chdate: Date(timeIntervalSince1970: 1_700_000_000)
            )
            let folder = Folder.from(resource: resource, orgId: "dev")
            let repo = self.makeRepo()

            try await repo.upsert(folder)
            let loaded = try await repo.find(id: "evil", orgId: "dev")

            let unwrapped = try XCTUnwrap(loaded)
            XCTAssertFalse(unwrapped.name.contains("/"))
            XCTAssertNil(unwrapped.name.range(of: ".."))
        }
    }

#endif
