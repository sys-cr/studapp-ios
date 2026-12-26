//
// CoreDataBlubberRepositoriesTests.swift
// StudIpPlatform / Tests / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Core Data implementations of the three Blubber repositories: channels
// (with the client-local read marker and the per-channel sync state),
// comment windows, and the outbox.
//
// iOS-only gate: Core Data in SPM on the macOS host does not currently
// run stably with our `Bundle.module` path.
//

#if os(iOS)

    import CoreData
    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    private enum Fixture {
        static let now = Date(timeIntervalSince1970: 1_789_812_000)

        static func thread(
            _ id: String,
            orgId: String = "dev",
            contextType: BlubberContextType = .course,
            contextId: String? = "course-1",
            latestActivity: Date? = now,
            serverUnseen: Int? = 3,
            localVisitedAt: Date? = nil
        ) -> BlubberThread {
            BlubberThread(
                id: id, orgId: orgId, contextType: contextType, contextId: contextId,
                name: "Kanal \(id)", bodyHtml: nil, isCommentable: true, isWritable: false,
                isFollowed: true, latestActivity: latestActivity, mkdate: self.now, chdate: self.now,
                serverUnseenCount: serverUnseen, localVisitedAt: localVisitedAt
            )
        }

        static func comment(
            _ id: String,
            threadId: String = "t1",
            orgId: String = "dev",
            secondsAgo: TimeInterval
        ) -> BlubberComment {
            let stamp = self.now.addingTimeInterval(-secondsAgo)
            return BlubberComment(
                id: id, orgId: orgId, threadId: threadId, authorId: "u1", authorName: "Uta",
                bodyHtml: "<p>\(id)</p>", bodyPlain: id, contentRaw: id, isWritable: false,
                mkdate: stamp, chdate: stamp
            )
        }

        static func outboxItem(
            _ id: String,
            orgId: String = "dev",
            state: BlubberOutboxItem.State
        ) -> BlubberOutboxItem {
            BlubberOutboxItem(
                id: id, orgId: orgId, threadId: "t1", authorId: "me", content: "Hallo",
                createdAt: self.now, attempt: 2, state: state
            )
        }
    }

    final class CoreDataBlubberThreadRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataBlubberThreadRepository {
            CoreDataBlubberThreadRepository(controller: PersistenceController(inMemory: true))
        }

        func test_upsert_thenFind_roundtrip() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([Fixture.thread("t1")])
            let result1 = try await repo.find(id: "t1", orgId: "dev")
            let found = try XCTUnwrap(result1)
            XCTAssertEqual(found.contextType, .course)
            XCTAssertEqual(found.contextId, "course-1")
            XCTAssertEqual(found.serverUnseenCount, 3)
            XCTAssertEqual(found.latestActivity, Fixture.now)
            XCTAssertNil(found.localVisitedAt)
        }

        func test_upsert_preservesLocalReadMarkerAndSyncState() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([Fixture.thread("t1")])
            try await repo.setLocalVisitedAt(Fixture.now, forId: "t1", orgId: "dev")
            var state = BlubberChannelSyncState()
            state.pollCount = 4
            try await repo.setSyncState(state, forId: "t1", orgId: "dev")

            try await repo.upsertAll([Fixture.thread("t1", serverUnseen: 9)])

            let result2 = try await repo.find(id: "t1", orgId: "dev")
            let found = try XCTUnwrap(result2)
            XCTAssertEqual(found.serverUnseenCount, 9)
            XCTAssertEqual(found.localVisitedAt, Fixture.now)
            let result3 = try await repo.syncState(forId: "t1", orgId: "dev")
            XCTAssertEqual(result3, state)
        }

        func test_syncState_isNilBeforeFirstSync() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([Fixture.thread("t1")])
            let result4 = try await repo.syncState(forId: "t1", orgId: "dev")
            XCTAssertNil(result4)
        }

        func test_all_sortsByLatestActivityDescending_emptyChannelsLast() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                Fixture.thread("old", latestActivity: Fixture.now.addingTimeInterval(-3_600)),
                Fixture.thread("empty", latestActivity: nil),
                Fixture.thread("new", latestActivity: Fixture.now)
            ])
            let ids = try await repo.all(forOrgId: "dev").map(\.id)
            XCTAssertEqual(ids, ["new", "old", "empty"])
        }

        func test_threadForCourse_findsTheCourseChannelOnly() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                Fixture.thread("c", contextId: "course-1"),
                Fixture.thread("p", contextType: .public, contextId: nil),
                Fixture.thread("other-org", orgId: "hs2", contextId: "course-1")
            ])
            let courseThread = try await repo.thread(forCourseId: "course-1", orgId: "dev")
            XCTAssertEqual(courseThread?.id, "c")
            let result5 = try await repo.thread(forCourseId: "course-9", orgId: "dev")
            XCTAssertNil(result5)
        }

        func test_reconcileAll_dropsChannelsTheServerNoLongerLists() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([Fixture.thread("keep"), Fixture.thread("gone")])
            try await repo.reconcileAll([Fixture.thread("keep")], orgId: "dev")
            let result6 = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(result6.map(\.id), ["keep"])
        }

        func test_delete_removesOneChannel() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([Fixture.thread("a"), Fixture.thread("b")])
            try await repo.delete(id: "a", orgId: "dev")
            let remaining = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(remaining.map(\.id), ["b"])
        }

        func test_deleteAll_isScopedToOrg() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([Fixture.thread("a"), Fixture.thread("b", orgId: "hs2")])
            try await repo.deleteAll(forOrgId: "dev")
            let result7 = try await repo.all(forOrgId: "dev")
            XCTAssertTrue(result7.isEmpty)
            let result8 = try await repo.all(forOrgId: "hs2")
            XCTAssertEqual(result8.count, 1)
        }
    }

    final class CoreDataBlubberCommentRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataBlubberCommentRepository {
            CoreDataBlubberCommentRepository(controller: PersistenceController(inMemory: true))
        }

        private func seed(_ repo: CoreDataBlubberCommentRepository, count: Int) async throws {
            try await repo
                .upsertAll((1 ... count).map { Fixture.comment("c\($0)", secondsAgo: Double(count - $0) * 60) })
        }

        func test_window_returnsNewestCommentsInTimelineOrder() async throws {
            let repo = self.makeRepo()
            try await self.seed(repo, count: 10)
            let window = try await repo.window(threadId: "t1", orgId: "dev", before: nil, limit: 3)
            XCTAssertEqual(window.map(\.id), ["c8", "c9", "c10"])
        }

        func test_window_beforeCursor_isStrict() async throws {
            let repo = self.makeRepo()
            try await self.seed(repo, count: 10)
            let cursor = Fixture.now.addingTimeInterval(-2 * 60) // mkdate of c8
            let window = try await repo.window(threadId: "t1", orgId: "dev", before: cursor, limit: 3)
            XCTAssertEqual(window.map(\.id), ["c5", "c6", "c7"])
        }

        func test_window_isScopedToThreadAndOrg() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                Fixture.comment("mine", secondsAgo: 10),
                Fixture.comment("other-thread", threadId: "t2", secondsAgo: 5),
                Fixture.comment("other-org", orgId: "hs2", secondsAgo: 1)
            ])
            let result9 = try await repo.window(threadId: "t1", orgId: "dev", before: nil, limit: 50)
            XCTAssertEqual(result9.map(\.id), ["mine"])
        }

        func test_all_andCount_coverTheWholeChannel() async throws {
            let repo = self.makeRepo()
            try await self.seed(repo, count: 7)
            let result10 = try await repo.count(threadId: "t1", orgId: "dev")
            XCTAssertEqual(result10, 7)
            let stored = try await repo.all(threadId: "t1", orgId: "dev")
            XCTAssertEqual(stored.first?.id, "c1")
        }

        func test_upsert_keepsTheAuthorAvatar() async throws {
            let repo = self.makeRepo()
            let base = Fixture.comment("c1", secondsAgo: 60)
            let withAvatar = BlubberComment(
                id: base.id, orgId: base.orgId, threadId: base.threadId, authorId: base.authorId,
                authorName: base.authorName, bodyHtml: base.bodyHtml, bodyPlain: base.bodyPlain,
                contentRaw: base.contentRaw, isWritable: base.isWritable, mkdate: base.mkdate, chdate: base.chdate,
                authorAvatarURL: URL(string: "https://hs.example/avatar_medium.webp")
            )
            try await repo.upsertAll([withAvatar])
            let stored = try await repo.all(threadId: "t1", orgId: "dev")
            XCTAssertEqual(stored.first?.authorAvatarURL?.absoluteString, "https://hs.example/avatar_medium.webp")
        }

        func test_upsert_replacesEditedComment() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([Fixture.comment("c1", secondsAgo: 60)])
            var edited = Fixture.comment("c1", secondsAgo: 60)
            edited = BlubberComment(
                id: edited.id, orgId: edited.orgId, threadId: edited.threadId, authorId: edited.authorId,
                authorName: edited.authorName, bodyHtml: "<p>neu</p>", bodyPlain: "neu", contentRaw: "neu",
                isWritable: true, mkdate: edited.mkdate, chdate: Fixture.now
            )
            try await repo.upsertAll([edited])
            let stored = try await repo.all(threadId: "t1", orgId: "dev")
            XCTAssertEqual(stored.count, 1)
            XCTAssertEqual(stored.first?.bodyPlain, "neu")
            XCTAssertEqual(stored.first?.chdate, Fixture.now)
        }

        func test_delete_ids_removesOnlyThose() async throws {
            let repo = self.makeRepo()
            try await self.seed(repo, count: 5)
            try await repo.delete(ids: ["c2", "c4"], orgId: "dev")
            let result11 = try await repo.all(threadId: "t1", orgId: "dev")
            XCTAssertEqual(result11.map(\.id), ["c1", "c3", "c5"])
        }

        func test_deleteAll_forThread_andForOrg() async throws {
            let repo = self.makeRepo()
            try await repo.upsertAll([
                Fixture.comment("a", secondsAgo: 3), Fixture.comment("b", threadId: "t2", secondsAgo: 2),
                Fixture.comment("c", orgId: "hs2", secondsAgo: 1)
            ])
            try await repo.deleteAll(threadId: "t1", orgId: "dev")
            let result12 = try await repo.count(threadId: "t1", orgId: "dev")
            XCTAssertEqual(result12, 0)
            let result13 = try await repo.count(threadId: "t2", orgId: "dev")
            XCTAssertEqual(result13, 1)
            try await repo.deleteAll(forOrgId: "dev")
            let result14 = try await repo.count(threadId: "t2", orgId: "dev")
            XCTAssertEqual(result14, 0)
            let result15 = try await repo.count(threadId: "t1", orgId: "hs2")
            XCTAssertEqual(result15, 1)
        }
    }

    final class CoreDataBlubberOutboxRepositoryTests: XCTestCase {
        private func makeRepo() -> CoreDataBlubberOutboxRepository {
            CoreDataBlubberOutboxRepository(controller: PersistenceController(inMemory: true))
        }

        func test_foreignCommentIds_surviveTheStore() async throws {
            let repo = self.makeRepo()
            var item = Fixture.outboxItem("known", state: .sending)
            item.foreignCommentIds = ["srv-1", "srv-2"]
            try await repo.save(item)
            let stored = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(stored, [item])
        }

        /// Rows of earlier versions hold the bare state.
        func test_rowWithTheBareState_isRead() async throws {
            let controller = PersistenceController(inMemory: true)
            let repo = CoreDataBlubberOutboxRepository(controller: controller)
            let item = Fixture.outboxItem("old", state: .pending(nextAttemptAt: Fixture.now))
            try await repo.save(item)
            let bare = try JSONEncoder().encode(item.state).base64EncodedString()
            try await controller.perform { context in
                let request = NSFetchRequest<NSManagedObject>(entityName: "CDBlubberOutboxItem")
                try context.fetch(request).first?.setValue(bare, forKey: "stateJson")
            }
            let stored = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(stored, [item])
        }

        func test_rowWithAnUnreadableState_countsAsFailed_andHidesNoOther() async throws {
            let controller = PersistenceController(inMemory: true)
            let repo = CoreDataBlubberOutboxRepository(controller: controller)
            try await repo.save(Fixture.outboxItem("broken", state: .sending))
            try await controller.perform { context in
                let request = NSFetchRequest<NSManagedObject>(entityName: "CDBlubberOutboxItem")
                try context.fetch(request).first?.setValue("not a state", forKey: "stateJson")
            }
            try await repo.save(Fixture.outboxItem("fine", state: .sending))
            let states = try await repo.all(forOrgId: "dev").reduce(into: [:]) { $0[$1.id] = $1.state }
            XCTAssertEqual(states, ["broken": .failed(status: 0), "fine": .sending])
        }

        func test_save_thenAll_roundtripsEveryState() async throws {
            let repo = self.makeRepo()
            let items = [
                Fixture.outboxItem("a", state: .pending(nextAttemptAt: Fixture.now)),
                Fixture.outboxItem("b", state: .sending),
                Fixture.outboxItem("c", state: .failed(status: 422))
            ]
            for item in items {
                try await repo.save(item)
            }
            let stored = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(Set(stored), Set(items))
        }

        func test_save_replacesExistingItem() async throws {
            let repo = self.makeRepo()
            try await repo.save(Fixture.outboxItem("a", state: .sending))
            try await repo.save(Fixture.outboxItem("a", state: .failed(status: 403)))
            let stored = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(stored.count, 1)
            XCTAssertEqual(stored.first?.state, .failed(status: 403))
        }

        func test_remove_andDeleteAll_areScoped() async throws {
            let repo = self.makeRepo()
            try await repo.save(Fixture.outboxItem("a", state: .sending))
            try await repo.save(Fixture.outboxItem("b", state: .sending))
            try await repo.save(Fixture.outboxItem("c", orgId: "hs2", state: .sending))
            try await repo.remove(id: "a", orgId: "dev")
            let result16 = try await repo.all(forOrgId: "dev")
            XCTAssertEqual(result16.map(\.id), ["b"])
            try await repo.deleteAll(forOrgId: "dev")
            let result17 = try await repo.all(forOrgId: "dev")
            XCTAssertTrue(result17.isEmpty)
            let result18 = try await repo.all(forOrgId: "hs2")
            XCTAssertEqual(result18.count, 1)
        }
    }

#endif
