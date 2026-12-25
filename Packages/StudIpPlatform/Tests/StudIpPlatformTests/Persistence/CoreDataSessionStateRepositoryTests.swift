//
//  CoreDataSessionStateRepositoryTests.swift
//  StudIpPlatform / Tests / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests against the Core Data implementation of the
//  SessionStateRepository protocol.
//
//  **iOS-only test gate:** SPM CLI on macOS does not compile
//  `.xcdatamodeld` into `.momd` (Xcode's iOS build does that via
//  `momc`). The Core Data tests therefore run **only on the iOS
//  simulator** (via `xcodebuild test`), not in the `swift test` CLI
//  run.
//

#if os(iOS)

    import CoreData
    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    /// Mutable value shared with a `@Sendable` hook.
    private final class LockedBox<Value>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Value
        init(_ value: Value) {
            self.stored = value
        }

        var value: Value {
            self.lock.withLock { self.stored }
        }

        func append<Element>(_ element: Element) where Value == [Element] {
            self.lock.withLock { self.stored.append(element) }
        }
    }

    final class CoreDataSessionStateRepositoryTests: XCTestCase {
        // MARK: - Helper

        /// Fresh in-memory stack per test – no data shared between tests
        /// (`StudIpCore` test convention: no shared mutable state).
        private func makeRepo() -> CoreDataSessionStateRepository {
            let controller = PersistenceController(inMemory: true)
            return CoreDataSessionStateRepository(controller: controller)
        }

        // MARK: - Roundtrip

        func test_save_thenLoad_roundtrip() async throws {
            let repo = self.makeRepo()
            let session = try PersistenceTestFixtures.freshSession()

            try await repo.save(session)
            let loaded = try await repo.loadCurrentSession()

            let unwrapped = try XCTUnwrap(loaded)
            XCTAssertEqual(unwrapped.orgId, session.orgId)
            XCTAssertEqual(unwrapped.subClaim, session.subClaim)
            XCTAssertEqual(
                unwrapped.loggedInAt.timeIntervalSince1970,
                session.loggedInAt.timeIntervalSince1970,
                accuracy: 0.001
            )
            XCTAssertEqual(unwrapped.orgSnapshot, session.orgSnapshot)
        }

        func test_loadCurrentSession_returnsNilWhenEmpty() async throws {
            let repo = self.makeRepo()

            let loaded = try await repo.loadCurrentSession()

            XCTAssertNil(loaded)
        }

        func test_save_overwritesExistingSession() async throws {
            let repo = self.makeRepo()
            let firstSession = try PersistenceTestFixtures.freshSession(
                for: PersistenceTestFixtures.devOrg
            )
            let secondSession = try PersistenceTestFixtures.freshSession(
                for: PersistenceTestFixtures.nordOrg
            )

            try await repo.save(firstSession)
            try await repo.save(secondSession)
            let loaded = try await repo.loadCurrentSession()

            let unwrapped = try XCTUnwrap(loaded)
            XCTAssertEqual(unwrapped.orgId, "nord", "Last save() must win")
        }

        func test_clearCurrentSession_makesLoadReturnNil() async throws {
            let repo = self.makeRepo()
            try await repo.save(PersistenceTestFixtures.freshSession())

            try await repo.clearCurrentSession()
            let loaded = try await repo.loadCurrentSession()

            XCTAssertNil(loaded)
        }

        func test_clearCurrentSession_isIdempotent() async throws {
            let repo = self.makeRepo()

            // Double clear without a previous save must not throw.
            try await repo.clearCurrentSession()
            try await repo.clearCurrentSession()
        }

        // MARK: - Field updates (cold-start hooks for / F-1b)

        func test_updateLastForegroundAt_changesOnlyThatField() async throws {
            let repo = self.makeRepo()
            let original = try PersistenceTestFixtures.freshSession(
                now: Date(timeIntervalSince1970: 1_000_000)
            )
            try await repo.save(original)
            let newForeground = Date(timeIntervalSince1970: 2_000_000)

            try await repo.updateLastForegroundAt(newForeground)
            let result = try await repo.loadCurrentSession()
            let loaded = try XCTUnwrap(result)

            XCTAssertEqual(
                loaded.lastForegroundAt.timeIntervalSince1970,
                newForeground.timeIntervalSince1970,
                accuracy: 0.001
            )
            XCTAssertEqual(
                loaded.loggedInAt.timeIntervalSince1970,
                original.loggedInAt.timeIntervalSince1970,
                accuracy: 0.001,
                "loggedInAt must not be changed"
            )
            XCTAssertEqual(loaded.orgId, original.orgId)
        }

        func test_updateLastBackgroundedAt_setsField() async throws {
            let repo = self.makeRepo()
            try await repo.save(PersistenceTestFixtures.freshSession())
            let backgrounded = Date(timeIntervalSince1970: 3_000_000)

            try await repo.updateLastBackgroundedAt(backgrounded)
            let result = try await repo.loadCurrentSession()
            let loaded = try XCTUnwrap(result)

            XCTAssertEqual(
                loaded.lastBackgroundedAt?.timeIntervalSince1970,
                backgrounded.timeIntervalSince1970
            )
        }

        func test_updateLastSessionDidShowHomeAt_setsField() async throws {
            let repo = self.makeRepo()
            try await repo.save(PersistenceTestFixtures.freshSession())
            let homeShown = Date(timeIntervalSince1970: 4_000_000)

            try await repo.updateLastSessionDidShowHomeAt(homeShown)
            let result = try await repo.loadCurrentSession()
            let loaded = try XCTUnwrap(result)

            XCTAssertEqual(
                loaded.lastSessionDidShowHomeAt?.timeIntervalSince1970,
                homeShown.timeIntervalSince1970
            )
        }

        // MARK: - Several rows

        /// Two session rows (an older build, a raced save): the newest
        /// sign-in is the session, and the stale row is dropped – an
        /// unsorted `fetchLimit 1` returned an arbitrary one.
        func test_loadCurrentSession_withSeveralRows_returnsNewestAndDropsTheRest() async throws {
            let controller = PersistenceController(inMemory: true)
            let repo = CoreDataSessionStateRepository(controller: controller)
            let old = Date(timeIntervalSince1970: 1_700_000_000)
            let new = old.addingTimeInterval(86_400)
            try await controller.perform { context in
                for (orgId, loggedInAt) in [("nord", new), ("dev", old)] {
                    let row = NSEntityDescription.insertNewObject(forEntityName: "CDSessionState", into: context)
                    row.setValue(orgId, forKey: "orgId")
                    row.setValue(loggedInAt, forKey: "loggedInAt")
                    row.setValue(loggedInAt, forKey: "lastForegroundAt")
                    row.setValue(Data(), forKey: "orgSnapshot")
                }
            }

            let loaded = try await repo.loadCurrentSession()
            let rows = try await controller.perform { context in
                try context.count(for: NSFetchRequest<NSManagedObject>(entityName: "CDSessionState"))
            }

            XCTAssertEqual(loaded?.orgId, "nord")
            XCTAssertEqual(rows, 1)
        }

        /// A sign-in of another user into the same org replaces a
        /// session a teardown did not remove – the previous user's rows go
        /// with it, and the hook hears about it.
        func test_save_ofAnotherAccount_wipesThePreviousTenantData() async throws {
            let controller = PersistenceController(inMemory: true)
            let replaced = LockedBox<[String]>([])
            let repo = CoreDataSessionStateRepository(controller: controller) { previous, _ in
                // The caller revokes the old sign-in at the site named here.
                XCTAssertNotNil(previous.decodeOrgSnapshot())
                replaced.append(previous.orgId)
            }
            let courses = CoreDataCourseRepository(controller: controller)
            try await repo.save(PersistenceTestFixtures.freshSession(subClaim: "user-a"))
            try await courses.upsert(PersistenceTestFixtures.course(id: "c-a"))

            try await repo.save(PersistenceTestFixtures.freshSession(subClaim: "user-b"))

            let left = try await courses.all(forOrgId: "dev")
            let session = try await repo.loadCurrentSession()
            XCTAssertTrue(left.isEmpty, "the previous user's courses must not reach the next one")
            XCTAssertEqual(session?.subClaim, "user-b")
            XCTAssertEqual(replaced.value, ["dev"])
        }

        /// The same account (or an unknown `sub`) keeps its data.
        func test_save_ofTheSameAccount_keepsTheData() async throws {
            let controller = PersistenceController(inMemory: true)
            let repo = CoreDataSessionStateRepository(controller: controller)
            let courses = CoreDataCourseRepository(controller: controller)
            try await repo.save(PersistenceTestFixtures.freshSession(subClaim: "user-a"))
            try await courses.upsert(PersistenceTestFixtures.course(id: "c-a"))

            try await repo.save(PersistenceTestFixtures.freshSession(subClaim: "user-a"))
            try await repo.save(PersistenceTestFixtures.freshSession(subClaim: nil))

            let left = try await courses.all(forOrgId: "dev")
            XCTAssertEqual(left.map(\.id), ["c-a"])
        }

        // MARK: - Snapshot decode

        func test_orgSnapshot_decodesBackToOrganization() async throws {
            let repo = self.makeRepo()
            let session = try PersistenceTestFixtures.freshSession(
                for: PersistenceTestFixtures.nordOrg
            )

            try await repo.save(session)
            let result = try await repo.loadCurrentSession()
            let loaded = try XCTUnwrap(result)
            let decoded = try XCTUnwrap(loaded.decodeOrgSnapshot())

            XCTAssertEqual(decoded.id, "nord")
            XCTAssertEqual(decoded.title, "Universität Nordstadt")
        }
    }

#endif
