//
//  CoreDataBatchUpsertTests.swift
//  StudIpPlatform / Tests / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Guards the batched `upsertAll` path shared by every Core Data
//  repository: one keyed fetch per org and chunk rather than a lookup per
//  element. This pins the behaviour that path must preserve –
//  mixed insert/update over a batch larger than the fetch chunk size,
//  tenant isolation for identical ids in different orgs, and duplicate
//  keys inside one batch collapsing onto a single row.
//
//  iOS-only: the SPM CLI on macOS does not compile `.xcdatamodeld` →
//  these run under the simulator test gate like the other Core Data tests.
//

#if os(iOS)

    import CoreData
    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataBatchUpsertTests: XCTestCase {
        private let orgId = "org-batch-a"
        private let otherOrgId = "org-batch-b"

        // MARK: - Mixed insert / update at scale

        /// A batch larger than the fetch chunk size that updates existing
        /// rows and inserts new ones must end with exactly one row per id
        /// and the new payload on every one of them.
        func test_upsertAll_mixedInsertAndUpdate_keepsOneRowPerId() async throws {
            let controller = PersistenceController(inMemory: true)
            let repo = CoreDataCourseRepository(controller: controller)
            let existingCount = PersistenceController.upsertFetchChunkSize + 200

            try await repo.upsertAll(
                (0 ..< existingCount).map { self.course(index: $0, title: "before") }
            )

            // Second pass: re-send every existing course with a new title
            // and append the same amount again as fresh inserts.
            let secondPass = (0 ..< existingCount * 2).map { self.course(index: $0, title: "after") }
            try await repo.upsertAll(secondPass)

            let stored = try await repo.all(forOrgId: self.orgId)
            XCTAssertEqual(stored.count, existingCount * 2, "Every id must map to exactly one row")
            XCTAssertEqual(Set(stored.map(\.id)).count, stored.count, "No duplicate rows")
            XCTAssertTrue(
                stored.allSatisfy { $0.title == "after" },
                "Updates must reach the existing rows, not only the inserts"
            )
        }

        // MARK: - Tenant isolation

        /// The same course id in two orgs stays two independent rows – the
        /// batch fetch is org-scoped, so org B's row must not be recycled
        /// for org A's payload.
        func test_upsertAll_sameIdInTwoOrgs_staysTenantScoped() async throws {
            let controller = PersistenceController(inMemory: true)
            let repo = CoreDataCourseRepository(controller: controller)

            try await repo.upsertAll([
                self.course(index: 1, title: "org-a", orgId: self.orgId),
                self.course(index: 1, title: "org-b", orgId: self.otherOrgId)
            ])

            let inA = try await repo.all(forOrgId: self.orgId)
            let inB = try await repo.all(forOrgId: self.otherOrgId)
            XCTAssertEqual(inA.count, 1)
            XCTAssertEqual(inB.count, 1)
            XCTAssertEqual(inA.first?.title, "org-a")
            XCTAssertEqual(inB.first?.title, "org-b")
        }

        // MARK: - Duplicates inside one batch

        /// Two entries with the same id in a single batch collapse onto one
        /// row, last write winning (the previous per-element lookup behaved
        /// the same way via the context's pending changes).
        func test_upsertAll_duplicateIdInOneBatch_collapsesToSingleRow() async throws {
            let controller = PersistenceController(inMemory: true)
            let repo = CoreDataCourseRepository(controller: controller)

            try await repo.upsertAll([
                self.course(index: 7, title: "first"),
                self.course(index: 7, title: "second")
            ])

            let stored = try await repo.all(forOrgId: self.orgId)
            XCTAssertEqual(stored.count, 1)
            XCTAssertEqual(stored.first?.title, "second")
        }

        // MARK: - Fixtures

        private func course(index: Int, title: String, orgId: String? = nil) -> Course {
            Course(
                id: "course-\(index)",
                orgId: orgId ?? self.orgId,
                semesterId: "sem-1",
                title: title
            )
        }
    }

#endif
