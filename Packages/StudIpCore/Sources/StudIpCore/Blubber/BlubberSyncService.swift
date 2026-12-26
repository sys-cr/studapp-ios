//
// BlubberSyncService.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Drives the IO-free BlubberChannelSyncEngine against the JSON:API and
// the repositories. One in-flight sync per channel and per list; the
// per-course gate removes a channel locally when the server answers
// 403/404. Timers live with the callers (open, poll, foreground, network
// change all end up in `syncChannel` / `syncList`).
//

import Foundation

/// Sync façade for Blubber channels and the conversation list.
public actor BlubberSyncService {
    /// Result of one sync call.
    public enum Outcome: Sendable, Equatable {
        /// The server answered; `fetched` comments or channels arrived.
        case synced(fetched: Int)
        /// The server denies the channel (403/404); it was removed locally.
        case unavailable
        /// Transport or server failure; local state is untouched.
        case failed(status: Int?)
    }

    private let clientProvider: @Sendable (String) async throws -> JsonApiClient
    private let threadRepository: any BlubberThreadRepository
    private let commentRepository: any BlubberCommentRepository
    private let now: @Sendable () -> Date
    /// Session generation; a sync started before a logout persists nothing.
    private let sessionEpoch: SessionEpoch
    private var inFlight: [String: Task<Outcome, Never>] = [:]
    /// What the running sync of a channel loads, when that is older history.
    private var historyTriggers: [String: BlubberSyncTrigger] = [:]
    /// Running retention passes per channel key. A pass and a sync of the
    /// same channel never overlap: both read the loaded ranges, suspend and
    /// write them back.
    private var retentions: [String: Task<Void, Never>] = [:]

    static let listPageSize = 100
    private static let windowLimit = BlubberChannelSyncEngine.windowLimit
    private static let iso8601: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    /// Creates the service with injected dependencies.
    public init(
        clientProvider: @Sendable @escaping (String) async throws -> JsonApiClient,
        threadRepository: any BlubberThreadRepository,
        commentRepository: any BlubberCommentRepository,
        now: @Sendable @escaping () -> Date = { Date() },
        sessionEpoch: SessionEpoch = .shared
    ) {
        self.clientProvider = clientProvider
        self.threadRepository = threadRepository
        self.commentRepository = commentRepository
        self.now = now
        self.sessionEpoch = sessionEpoch
    }

    // MARK: - Channel

    /// Syncs one channel for `trigger`. A call joins the running sync of the
    /// channel, unless it asks for older history that this one does not load:
    /// then it runs right after it.
    @discardableResult
    public func syncChannel(threadId: String, orgId: String, trigger: BlubberSyncTrigger) async -> Outcome {
        let epoch = self.sessionEpoch.current
        let key = Self.channelKey(threadId: threadId, orgId: orgId)
        // The pass clears its own entry before it ends.
        while let retention = self.retentions[key] {
            await retention.value
        }
        while trigger.isHistory, let running = self.inFlight[key], self.historyTriggers[key] != trigger {
            _ = await running.value
            if self.inFlight[key] == running { self.inFlight[key] = nil }
        }
        if self.inFlight[key] == nil { self.historyTriggers[key] = trigger.isHistory ? trigger : nil }
        return await self.coalesced(key: key) { [self] in
            await self.runChannel(threadId: threadId, orgId: orgId, trigger: trigger, epoch: epoch)
        }
    }

    private static func channelKey(threadId: String, orgId: String) -> String {
        "channel|\(orgId)|\(threadId)"
    }

    /// Marks the channel read up to its newest stored comment.
    public func markVisited(threadId: String, orgId: String) async {
        let window = try? await self.commentRepository.window(threadId: threadId, orgId: orgId, before: nil, limit: 1)
        guard let newest = window?.last else { return }
        try? await self.threadRepository.setLocalVisitedAt(newest.mkdate, forId: threadId, orgId: orgId)
    }

    /// Comments by others newer than the local read marker; before the
    /// first visit the server's count stands in. Comments by
    /// `hiddenAuthorIds` (people the user hid) never count.
    public func unreadCount(
        threadId: String,
        orgId: String,
        currentUserId: String,
        hiddenAuthorIds: Set<String> = []
    ) async -> Int {
        let thread = try? await self.threadRepository.find(id: threadId, orgId: orgId)
        let comments = await (try? self.commentRepository.all(threadId: threadId, orgId: orgId)) ?? []
        if thread?.localVisitedAt == nil, comments.isEmpty, let server = thread?.serverUnseenCount {
            return server
        }
        return BlubberChannelSyncEngine.unreadCount(
            in: comments,
            visitedAt: thread?.localVisitedAt,
            currentUserId: currentUserId,
            hiddenAuthorIds: hiddenAuthorIds
        )
    }

    /// Whether any locally stored channel holds unread messages. Reads the
    /// local store only – no request, so the home tile can show a marker
    /// without background polling. Comments by
    /// `hiddenAuthorIds` never count.
    public func hasUnread(orgId: String, currentUserId: String, hiddenAuthorIds: Set<String> = []) async -> Bool {
        let threads = await (try? self.threadRepository.all(forOrgId: orgId)) ?? []
        for thread in threads {
            let count = await self.unreadCount(
                threadId: thread.id, orgId: orgId, currentUserId: currentUserId, hiddenAuthorIds: hiddenAuthorIds
            )
            if count > 0 { return true }
        }
        return false
    }

    /// Applies the retention rule after the channel view goes away. Waits
    /// for a running sync of the channel, so neither overwrites the ranges
    /// the other one stored.
    public func closeChannel(threadId: String, orgId: String) async {
        let epoch = self.sessionEpoch.current
        let key = Self.channelKey(threadId: threadId, orgId: orgId)
        while let running = self.inFlight[key] {
            _ = await running.value
            if self.inFlight[key] == running { self.inFlight[key] = nil }
        }
        if let running = self.retentions[key] { return await running.value }
        let task = Task { [self] in
            await self.applyRetention(threadId: threadId, orgId: orgId, epoch: epoch)
            self.retentions[key] = nil
        }
        self.retentions[key] = task
        await task.value
    }

    private func applyRetention(threadId: String, orgId: String, epoch: SessionEpoch.Token) async {
        guard
            let comments = try? await self.commentRepository.all(threadId: threadId, orgId: orgId),
            var state = try? await self.threadRepository.syncState(forId: threadId, orgId: orgId)
        else { return }
        let thread = try? await self.threadRepository.find(id: threadId, orgId: orgId)
        let stale = BlubberChannelSyncEngine.retain(comments, visitedAt: thread?.localVisitedAt, state: &state)
        guard stale.isEmpty == false, self.sessionEpoch.isCurrent(epoch) else { return }
        try? await self.commentRepository.delete(ids: stale, orgId: orgId)
        try? await self.threadRepository.setSyncState(state, forId: threadId, orgId: orgId)
    }

    private func runChannel(
        threadId: String,
        orgId: String,
        trigger: BlubberSyncTrigger,
        epoch: SessionEpoch.Token
    ) async -> Outcome {
        let stored = try? await self.threadRepository.syncState(forId: threadId, orgId: orgId)
        var state = stored ?? BlubberChannelSyncState()
        guard let request = BlubberChannelSyncEngine.plan(trigger, state: &state) else {
            try? await self.threadRepository.setSyncState(state, forId: threadId, orgId: orgId)
            return .synced(fetched: 0)
        }
        guard let client = try? await self.clientProvider(orgId) else { return .failed(status: nil) }
        // Read before the request: a message sent or received while it runs is
        // missing in the answer without being gone.
        let known = await (try? self.commentRepository.all(threadId: threadId, orgId: orgId)) ?? []
        // A server that refused to sort is not asked to again.
        let isSorting = state.sinceInstallAnchor == nil
        do {
            let response = try await self.perform(
                request, threadId: threadId, orgId: orgId, isSorting: isSorting, client: client
            )
            // Signed out while the request ran: the comments belong to the
            // previous account and must not outlive the wipe.
            try self.sessionEpoch.check(epoch)
            try await self.persist(
                request, response: response, known: known, threadId: threadId, orgId: orgId, state: &state
            )
            return .synced(fetched: response.comments.count)
        } catch let error as JsonApiError where isSorting && BlubberCommentResource.isSortRejection(error) {
            let rejection = BlubberSyncResponse(
                comments: [], requestedLimit: 0, sortRejected: true, receivedAt: self.now()
            )
            try? await self.persist(
                request, response: rejection, known: known, threadId: threadId, orgId: orgId, state: &state
            )
            return .synced(fetched: 0)
        } catch let error as JsonApiError where error.status == 403 || error.status == 404 {
            try? await self.commentRepository.deleteAll(threadId: threadId, orgId: orgId)
            try? await self.threadRepository.delete(id: threadId, orgId: orgId)
            return .unavailable
        } catch let error as JsonApiError {
            return .failed(status: error.status)
        } catch {
            return .failed(status: nil)
        }
    }

    private func perform(
        _ request: BlubberSyncRequest,
        threadId: String,
        orgId: String,
        isSorting: Bool,
        client: JsonApiClient
    ) async throws -> BlubberSyncResponse {
        let (filters, sort, limit) = Self.query(for: request)
        let document = try await client.fetch(
            BlubberCommentResource.self,
            at: "blubber-threads/\(threadId)/comments",
            filters: filters,
            includes: ["author"],
            sort: isSorting ? sort : nil,
            fields: [
                "blubber-comments": BlubberCommentResource.sparseFields,
                "users": BlubberCommentResource.authorFields
            ],
            pageSize: limit
        )
        let names = BlubberComment.authorNames(from: document.included)
        let avatars = BlubberComment.authorAvatars(from: document.included)
        let comments = document.data.items.map {
            BlubberComment.from($0, orgId: orgId, threadId: threadId, authorNames: names, authorAvatars: avatars)
        }
        return BlubberSyncResponse(comments: comments, requestedLimit: limit, receivedAt: self.now())
    }

    private static func query(
        for request: BlubberSyncRequest
    ) -> (filters: [String: String], sort: String, limit: Int) {
        switch request {
        case let .tail(limit):
            ([:], "-mkdate", limit)
        case let .delta(since, limit):
            (["since": self.iso8601.string(from: since)], "mkdate", limit)
        case let .backfill(before, limit):
            (["before": self.iso8601.string(from: before)], "-mkdate", limit)
        }
    }

    private func persist(
        _ request: BlubberSyncRequest,
        response: BlubberSyncResponse,
        known: [BlubberComment],
        threadId: String,
        orgId: String,
        state: inout BlubberChannelSyncState
    ) async throws {
        for effect in BlubberChannelSyncEngine.apply(request, response: response, known: known, state: &state) {
            switch effect {
            case let .upsert(comments): try await self.commentRepository.upsertAll(comments)
            case let .delete(ids): try await self.commentRepository.delete(ids: ids, orgId: orgId)
            }
        }
        try await self.threadRepository.setSyncState(state, forId: threadId, orgId: orgId)
    }

    // MARK: - List

    /// Syncs the conversation list: `full` reconciles (deletions included),
    /// otherwise only channels with activity since the newest known one.
    @discardableResult
    public func syncList(orgId: String, full: Bool) async -> Outcome {
        let epoch = self.sessionEpoch.current
        return await self.coalesced(key: "list|\(orgId)") { [self] in
            await self.runList(orgId: orgId, full: full, epoch: epoch)
        }
    }

    private func runList(orgId: String, full: Bool, epoch: SessionEpoch.Token) async -> Outcome {
        guard let client = try? await self.clientProvider(orgId) else { return .failed(status: nil) }
        let since = full ? nil : await self.newestListActivity(orgId: orgId)
        var filters: [String: String] = [:]
        if let since {
            let overlapped = since.addingTimeInterval(-BlubberChannelSyncEngine.overlap)
            filters["since"] = Self.iso8601.string(from: overlapped)
        }
        do {
            let page = try await client.fetchAllPages(
                BlubberThreadResource.self,
                at: "blubber-threads",
                filters: filters,
                pageSize: Self.listPageSize,
                fields: ["blubber-threads": BlubberThreadResource.sparseFields]
            )
            let threads = page.resources.map { BlubberThread.from($0, orgId: orgId, localVisitedAt: nil) }
            try self.sessionEpoch.check(epoch)
            if since == nil {
                try await self.threadRepository.reconcileAll(threads, orgId: orgId)
            } else {
                try await self.threadRepository.upsertAll(threads)
            }
            return .synced(fetched: threads.count)
        } catch let error as JsonApiError {
            return .failed(status: error.status)
        } catch {
            return .failed(status: nil)
        }
    }

    private func newestListActivity(orgId: String) async -> Date? {
        let stored = await (try? self.threadRepository.all(forOrgId: orgId)) ?? []
        return stored.compactMap(\.latestActivity).max()
    }

    // MARK: - Own user

    /// The signed-in user's id, for a channel opened before the profile was
    /// stored.
    public func currentUserId(orgId: String) async throws -> String {
        try await self.clientProvider(orgId).currentUserId()
    }

    // MARK: - Search

    /// Channels matching `query` on the server (thread text and comments).
    /// The results are not stored: a search is a view, not a sync.
    public func searchThreads(orgId: String, query: String) async throws -> [BlubberThread] {
        let client = try await self.clientProvider(orgId)
        let page = try await client.fetchAllPages(
            BlubberThreadResource.self,
            at: "blubber-threads",
            filters: ["search": query],
            pageSize: Self.listPageSize,
            fields: ["blubber-threads": BlubberThreadResource.sparseFields],
            allowsPartial: true
        )
        return page.resources.map { BlubberThread.from($0, orgId: orgId, localVisitedAt: nil) }
    }

    /// Messages of one channel matching `query`, newest first.
    public func searchComments(threadId: String, orgId: String, query: String) async throws -> [BlubberComment] {
        let client = try await self.clientProvider(orgId)
        let document = try await client.fetch(
            BlubberCommentResource.self,
            at: "blubber-threads/\(threadId)/comments",
            filters: ["search": query],
            includes: ["author"],
            sort: "-mkdate",
            fields: [
                "blubber-comments": BlubberCommentResource.sparseFields,
                "users": BlubberCommentResource.authorFields
            ],
            pageSize: Self.windowLimit
        )
        let names = BlubberComment.authorNames(from: document.included)
        let avatars = BlubberComment.authorAvatars(from: document.included)
        return document.data.items.map {
            BlubberComment.from($0, orgId: orgId, threadId: threadId, authorNames: names, authorAvatars: avatars)
        }
    }

    // MARK: - Session

    /// Cancels every in-flight sync and waits for it. A logout step between
    /// the epoch advance and the tenant wipe, so no channel or comment of
    /// the previous account is written after the wipe.
    public func reset() async {
        let running = Array(self.inFlight.values)
        self.inFlight.removeAll()
        for task in running {
            task.cancel()
        }
        for task in running {
            _ = await task.value
        }
        for task in Array(self.retentions.values) {
            await task.value
        }
    }

    // MARK: - Coalescing

    private func coalesced(key: String, _ work: @Sendable @escaping () async -> Outcome) async -> Outcome {
        if let running = self.inFlight[key] { return await running.value }
        let task = Task<Outcome, Never> { await work() }
        self.inFlight[key] = task
        let outcome = await task.value
        if self.inFlight[key] == task { self.inFlight[key] = nil }
        return outcome
    }
}
