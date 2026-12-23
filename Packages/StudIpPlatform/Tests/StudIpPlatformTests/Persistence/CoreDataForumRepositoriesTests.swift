//
//  CoreDataForumRepositoriesTests.swift
//  StudIpPlatform / Tests / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The forum stores: every field survives the round trip, a reconcile stays
//  inside its course or discussion and its institution, and the sort order.
//
//  iOS-only: the SPM CLI on macOS does not compile `.xcdatamodeld`.
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataForumRepositoriesTests: XCTestCase {
        private let now = Date(timeIntervalSince1970: 1_797_000_000)
        private var controller: PersistenceController!

        override func setUp() {
            super.setUp()
            self.controller = PersistenceController(inMemory: true)
        }

        // MARK: - Discussions

        func test_discussion_roundTrip() async throws {
            let repository = CoreDataForumDiscussionRepository(controller: self.controller)
            let full = ForumDiscussion(
                id: "d1", orgId: "a", courseId: "c1", topicId: "t1", title: "Frage", isSticky: true, isClosed: true,
                author: ForumAuthor(id: "u1", name: "Maxi", avatarUrl: "https://hs.example/a.png"),
                discussionType: ForumDiscussionType(id: "1", name: "Fragen", icon: "question"), postingsCount: 7,
                unreadPostingsCount: 3, recentActivity: self.now, mkdate: self.now, chdate: self.now, isMine: true,
                isSubscribed: true
            )
            let bare = self.discussion("d2")
            try await repository.upsertAll([full, bare])
            let first = try await repository.find(id: "d1", orgId: "a")
            let second = try await repository.find(id: "d2", orgId: "a")
            let foreign = try await repository.find(id: "d1", orgId: "b")
            XCTAssertEqual(first, full)
            XCTAssertEqual(second, bare)
            XCTAssertNil(foreign)
        }

        func test_discussions_areSortedStickyThenByActivity() async throws {
            let repository = CoreDataForumDiscussionRepository(controller: self.controller)
            try await repository.upsertAll([
                self.discussion("old", activity: -100), self.discussion("new", activity: 0),
                self.discussion("pinned", sticky: true, activity: -500)
            ])
            let sorted = try await repository.all(forCourseId: "c1", orgId: "a")
            XCTAssertEqual(sorted.map(\.id), ["pinned", "new", "old"])
        }

        func test_reconcileDiscussions_staysInsideCourseAndInstitution() async throws {
            let repository = CoreDataForumDiscussionRepository(controller: self.controller)
            try await repository.upsertAll([
                self.discussion("gone"), self.discussion("other-course", courseId: "c2"),
                self.discussion("gone", orgId: "b")
            ])
            try await repository.reconcile([self.discussion("kept")], courseId: "c1", orgId: "a")
            let own = try await repository.all(forOrgId: "a")
            let other = try await repository.all(forOrgId: "b")
            XCTAssertEqual(Set(own.map(\.id)), ["kept", "other-course"])
            XCTAssertEqual(other.map(\.id), ["gone"])
        }

        // MARK: - Postings

        func test_posting_roundTrip_withReactions() async throws {
            let repository = CoreDataForumPostingRepository(controller: self.controller)
            let posting = ForumPosting(
                id: "p1", orgId: "a", discussionId: "d1", parentId: "p0", bodyHtml: "<p>Hallo</p>", bodyPlain: "Hallo",
                isAnonymous: true, author: ForumAuthor(id: "u1", name: ""),
                reactions: [ForumReaction(id: "r1", orgId: "a", postingId: "p1", emoji: "👍", userId: "u2")],
                mkdate: self.now, chdate: self.now
            )
            try await repository.upsertAll([posting])
            let stored = try await repository.forDiscussion("d1", orgId: "a")
            XCTAssertEqual(stored, [posting])

            try await repository.upsertAll([self.posting("p1")])
            let cleared = try await repository.forDiscussion("d1", orgId: "a")
            XCTAssertEqual(cleared.first?.reactions, [])
        }

        func test_reconcilePostings_staysInsideDiscussionAndInstitution_oldestFirst() async throws {
            let repository = CoreDataForumPostingRepository(controller: self.controller)
            try await repository.upsertAll([
                self.posting("gone"), self.posting("elsewhere", discussionId: "d2"), self.posting("gone", orgId: "b")
            ])
            try await repository.reconcile(
                [self.posting("late", offset: 10), self.posting("early", offset: 5)], discussionId: "d1", orgId: "a"
            )
            let stream = try await repository.forDiscussion("d1", orgId: "a")
            let own = try await repository.all(forOrgId: "a")
            let other = try await repository.all(forOrgId: "b")
            XCTAssertEqual(stream.map(\.id), ["early", "late"])
            XCTAssertEqual(own.count, 3)
            XCTAssertEqual(other.map(\.id), ["gone"])
        }

        func test_deleteAll_clearsOneInstitution() async throws {
            let discussions = CoreDataForumDiscussionRepository(controller: self.controller)
            let postings = CoreDataForumPostingRepository(controller: self.controller)
            try await discussions.upsertAll([self.discussion("d1"), self.discussion("d1", orgId: "b")])
            try await postings.upsertAll([self.posting("p1"), self.posting("p1", orgId: "b")])
            try await self.controller.deleteAllData(forOrgId: "a")
            let gone = try await (discussions.all(forOrgId: "a").count, postings.all(forOrgId: "a").count)
            let left = try await (discussions.all(forOrgId: "b").count, postings.all(forOrgId: "b").count)
            XCTAssertEqual([gone.0, gone.1], [0, 0])
            XCTAssertEqual([left.0, left.1], [1, 1])
        }

        // MARK: - Fixtures

        private func discussion(
            _ id: String,
            orgId: String = "a",
            courseId: String = "c1",
            sticky: Bool = false,
            activity: TimeInterval? = nil
        ) -> ForumDiscussion {
            ForumDiscussion(
                id: id, orgId: orgId, courseId: courseId, topicId: nil, title: id, isSticky: sticky, isClosed: false,
                postingsCount: 1, unreadPostingsCount: 0,
                recentActivity: activity.map { self.now.addingTimeInterval($0) }, mkdate: self.now, chdate: self.now
            )
        }

        private func posting(
            _ id: String,
            orgId: String = "a",
            discussionId: String = "d1",
            offset: TimeInterval = 0
        ) -> ForumPosting {
            ForumPosting(
                id: id, orgId: orgId, discussionId: discussionId, bodyHtml: id, bodyPlain: id, isAnonymous: false,
                mkdate: self.now.addingTimeInterval(offset), chdate: self.now
            )
        }
    }

#endif
