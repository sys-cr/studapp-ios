//
//  ForumTestSupport.swift
//  StudIpCoreTests / Forum
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  In-memory forum repositories and sample values for the forum tests.
//

import Foundation
@testable import StudIpCore

struct ForumStoreFailure: Error {}

actor InMemoryForumDiscussionRepository: ForumDiscussionRepository {
    private var rows: [String: ForumDiscussion] = [:]

    init(_ discussions: [ForumDiscussion] = []) {
        for discussion in discussions {
            self.rows[discussion.id] = discussion
        }
    }

    func upsertAll(_ discussions: [ForumDiscussion]) async throws {
        for discussion in discussions {
            self.rows[discussion.id] = discussion
        }
    }

    func reconcile(_ discussions: [ForumDiscussion], courseId: String, orgId: String) async throws {
        self.rows = self.rows.filter { $0.value.courseId != courseId || $0.value.orgId != orgId }
        try await self.upsertAll(discussions)
    }

    func find(id: String, orgId: String) async throws -> ForumDiscussion? {
        self.rows[id].flatMap { $0.orgId == orgId ? $0 : nil }
    }

    func all(forCourseId courseId: String, orgId: String) async throws -> [ForumDiscussion] {
        self.rows.values.filter { $0.courseId == courseId && $0.orgId == orgId }.sorted { $0.id < $1.id }
    }

    func all(forOrgId orgId: String) async throws -> [ForumDiscussion] {
        self.rows.values.filter { $0.orgId == orgId }.sorted { $0.id < $1.id }
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows = self.rows.filter { $0.value.orgId != orgId }
    }
}

actor InMemoryForumPostingRepository: ForumPostingRepository {
    private var rows: [String: ForumPosting] = [:]
    private let failsUpsert: Bool

    init(_ postings: [ForumPosting] = [], failsUpsert: Bool = false) {
        self.failsUpsert = failsUpsert
        for posting in postings {
            self.rows[posting.id] = posting
        }
    }

    func upsertAll(_ postings: [ForumPosting]) async throws {
        if self.failsUpsert { throw ForumStoreFailure() }
        for posting in postings {
            self.rows[posting.id] = posting
        }
    }

    func reconcile(_ postings: [ForumPosting], discussionId: String, orgId: String) async throws {
        self.rows = self.rows.filter { $0.value.discussionId != discussionId || $0.value.orgId != orgId }
        for posting in postings {
            self.rows[posting.id] = posting
        }
    }

    func forDiscussion(_ discussionId: String, orgId: String) async throws -> [ForumPosting] {
        self.rows.values
            .filter { $0.discussionId == discussionId && $0.orgId == orgId }
            .sorted { $0.mkdate < $1.mkdate }
    }

    func all(forOrgId orgId: String) async throws -> [ForumPosting] {
        self.rows.values.filter { $0.orgId == orgId }.sorted { $0.mkdate < $1.mkdate }
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows = self.rows.filter { $0.value.orgId != orgId }
    }
}

enum ForumFixtures {
    static let orgId = "demo"
    static let now = Date(timeIntervalSince1970: 1_797_000_000)

    static func discussion(
        _ id: String,
        courseId: String = "course-1",
        author: ForumAuthor? = nil
    ) -> ForumDiscussion {
        ForumDiscussion(
            id: id, orgId: self.orgId, courseId: courseId, topicId: nil, title: id, isSticky: false,
            isClosed: false, author: author, postingsCount: 1, unreadPostingsCount: 0, mkdate: self.now,
            chdate: self.now
        )
    }

    static func posting(
        _ id: String,
        discussionId: String = "discussion-1",
        author: String? = "user-other",
        text: String = "Hallo",
        anonymous: Bool = false,
        reactions: [ForumReaction] = [],
        offset: TimeInterval = 0
    ) -> ForumPosting {
        ForumPosting(
            id: id, orgId: self.orgId, discussionId: discussionId, bodyHtml: "<p>\(text)</p>", bodyPlain: text,
            isAnonymous: anonymous, author: author.map { ForumAuthor(id: $0, name: anonymous ? "" : "Name \($0)") },
            reactions: reactions, mkdate: self.now.addingTimeInterval(offset),
            chdate: self.now.addingTimeInterval(offset)
        )
    }

    static func reaction(_ id: String, emoji: String, by userId: String?) -> ForumReaction {
        ForumReaction(id: id, orgId: self.orgId, postingId: "p", emoji: emoji, userId: userId)
    }
}
