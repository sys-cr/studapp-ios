// InMemoryBlubberRepositories.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Dictionary-backed Blubber repositories for service tests.

import Foundation
@testable import StudIpCore

actor InMemoryBlubberThreadRepository: BlubberThreadRepository {
    private var rows: [String: BlubberThread] = [:]
    private var states: [String: BlubberChannelSyncState] = [:]

    private func key(_ id: String, _ orgId: String) -> String {
        "\(orgId)|\(id)"
    }

    func upsertAll(_ threads: [BlubberThread]) async throws {
        for thread in threads {
            let key = self.key(thread.id, thread.orgId)
            let visited = thread.localVisitedAt ?? self.rows[key]?.localVisitedAt
            self.rows[key] = BlubberThread(
                id: thread.id, orgId: thread.orgId, contextType: thread.contextType, contextId: thread.contextId,
                name: thread.name, bodyHtml: thread.bodyHtml, isCommentable: thread.isCommentable,
                isWritable: thread.isWritable, isFollowed: thread.isFollowed, latestActivity: thread.latestActivity,
                mkdate: thread.mkdate, chdate: thread.chdate, serverUnseenCount: thread.serverUnseenCount,
                localVisitedAt: visited
            )
        }
    }

    func reconcileAll(_ threads: [BlubberThread], orgId: String) async throws {
        let keep = Set(threads.map(\.id))
        self.rows = self.rows.filter { $0.value.orgId != orgId || keep.contains($0.value.id) }
        try await self.upsertAll(threads)
    }

    func find(id: String, orgId: String) async throws -> BlubberThread? {
        self.rows[self.key(id, orgId)]
    }

    func all(forOrgId orgId: String) async throws -> [BlubberThread] {
        self.rows.values.filter { $0.orgId == orgId }
            .sorted { ($0.latestActivity ?? .distantPast) > ($1.latestActivity ?? .distantPast) }
    }

    func thread(forCourseId courseId: String, orgId: String) async throws -> BlubberThread? {
        self.rows.values.first { $0.orgId == orgId && $0.contextType == .course && $0.contextId == courseId }
    }

    func setLocalVisitedAt(_ date: Date, forId id: String, orgId: String) async throws {
        guard let existing = self.rows[self.key(id, orgId)] else { return }
        self.rows[self.key(id, orgId)] = BlubberThread(
            id: existing.id, orgId: existing.orgId, contextType: existing.contextType, contextId: existing.contextId,
            name: existing.name, bodyHtml: existing.bodyHtml, isCommentable: existing.isCommentable,
            isWritable: existing.isWritable, isFollowed: existing.isFollowed, latestActivity: existing.latestActivity,
            mkdate: existing.mkdate, chdate: existing.chdate, serverUnseenCount: existing.serverUnseenCount,
            localVisitedAt: date
        )
    }

    func syncState(forId id: String, orgId: String) async throws -> BlubberChannelSyncState? {
        self.states[self.key(
            id,
            orgId
        )]
    }

    func setSyncState(_ state: BlubberChannelSyncState, forId id: String, orgId: String) async throws {
        self.states[self.key(id, orgId)] = state
    }

    func delete(id: String, orgId: String) async throws {
        self.rows[self.key(id, orgId)] = nil
        self.states[self.key(id, orgId)] = nil
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows = self.rows.filter { $0.value.orgId != orgId }
        self.states = self.states.filter { $0.key.hasPrefix("\(orgId)|") == false }
    }
}

actor InMemoryBlubberCommentRepository: BlubberCommentRepository {
    private var rows: [String: BlubberComment] = [:]

    func upsertAll(_ comments: [BlubberComment]) async throws {
        for comment in comments {
            self.rows["\(comment.orgId)|\(comment.id)"] = comment
        }
    }

    func delete(ids: Set<String>, orgId: String) async throws {
        for id in ids {
            self.rows["\(orgId)|\(id)"] = nil
        }
    }

    func window(threadId: String, orgId: String, before: Date?, limit: Int) async throws -> [BlubberComment] {
        let all = try await self.all(threadId: threadId, orgId: orgId)
        let older = before.map { cursor in all.filter { $0.mkdate < cursor } } ?? all
        return Array(older.suffix(limit))
    }

    func all(threadId: String, orgId: String) async throws -> [BlubberComment] {
        self.rows.values.filter { $0.orgId == orgId && $0.threadId == threadId }.sortedByTimeline()
    }

    func count(threadId: String, orgId: String) async throws -> Int {
        try await self.all(threadId: threadId, orgId: orgId).count
    }

    func deleteAll(threadId: String, orgId: String) async throws {
        self.rows = self.rows.filter { $0.value.orgId != orgId || $0.value.threadId != threadId }
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows = self.rows.filter { $0.value.orgId != orgId }
    }
}

/// `@unchecked Sendable`: `drafts` is guarded by `lock`.
final class InMemoryBlubberDraftStore: BlubberDraftStore, @unchecked Sendable {
    private let lock = NSLock()
    private var drafts: [String: BlubberPrivateChatDraft] = [:]

    func load(forOrgId orgId: String) -> BlubberPrivateChatDraft? {
        self.lock.withLock { self.drafts[orgId] }
    }

    func save(_ draft: BlubberPrivateChatDraft?, forOrgId orgId: String) {
        self.lock.withLock { self.drafts[orgId] = draft }
    }
}
