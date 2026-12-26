//
// BlubberOutboxWorker.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Sends queued comments: one at a time per channel, backoff on
// transport and server errors, a final failure stays on the message,
// and – because the API has no idempotency key – a duplicate check
// against the channel before every retry.
//
// A drain belongs to the session it started in: it captures the session
// epoch, sends nothing once a logout advanced it, and `reset()` – a logout
// step – cancels and awaits the running drains, so no message of the
// previous account goes out, and no outbox row is written, after the wipe.
//

import Foundation

/// Delivers outbox items to the JSON:API.
public actor BlubberOutboxWorker {
    private let clientProvider: @Sendable (String) async throws -> JsonApiClient
    private let outboxRepository: any BlubberOutboxRepository
    private let commentRepository: any BlubberCommentRepository
    private let now: @Sendable () -> Date
    private let jitter: @Sendable () -> Double
    /// Session generation; a drain started before a logout sends nothing.
    private let sessionEpoch: SessionEpoch
    /// The running drain per organisation.
    private var drains: [String: Task<Void, Never>] = [:]

    /// How much further back a retry looks while the server clock is unknown.
    private static let unknownClockMargin: TimeInterval = 86_400

    /// Creates the worker; `jitter` supplies a uniform value in `0...1`.
    public init(
        clientProvider: @Sendable @escaping (String) async throws -> JsonApiClient,
        outboxRepository: any BlubberOutboxRepository,
        commentRepository: any BlubberCommentRepository,
        now: @Sendable @escaping () -> Date = { Date() },
        jitter: @Sendable @escaping () -> Double = { Double.random(in: 0 ... 1) },
        sessionEpoch: SessionEpoch = .shared
    ) {
        self.clientProvider = clientProvider
        self.outboxRepository = outboxRepository
        self.commentRepository = commentRepository
        self.now = now
        self.jitter = jitter
        self.sessionEpoch = sessionEpoch
    }

    /// Queues a comment and returns the local item.
    public func enqueue(
        threadId: String,
        orgId: String,
        authorId: String,
        content: String
    ) async throws -> BlubberOutboxItem {
        var item = BlubberOutboxItem(
            id: UUID().uuidString,
            orgId: orgId,
            threadId: threadId,
            authorId: authorId,
            content: content,
            createdAt: self.now(),
            state: .pending(nextAttemptAt: self.now())
        )
        let stored = await (try? self.commentRepository.all(threadId: threadId, orgId: orgId)) ?? []
        item.foreignCommentIds = Set(stored.filter { BlubberOutboxPolicy.matches(item, $0) }.map(\.id))
        try await self.outboxRepository.save(item)
        return item
    }

    /// Makes a failed item due again.
    public func retry(id: String, orgId: String) async throws {
        let items = try await self.outboxRepository.all(forOrgId: orgId)
        guard var item = items.first(where: { $0.id == id }) else { return }
        item.state = .pending(nextAttemptAt: self.now())
        try await self.outboxRepository.save(item)
    }

    /// Drops an item for good.
    public func discard(id: String, orgId: String) async throws {
        try await self.outboxRepository.remove(id: id, orgId: orgId)
    }

    /// `item` became `comment`; no other item may match it.
    private func settle(_ item: BlubberOutboxItem, as comment: BlubberComment) async {
        let queued = await (try? self.outboxRepository.all(forOrgId: item.orgId)) ?? []
        for var other in queued where other.id != item.id && other.threadId == item.threadId
            && BlubberOutboxPolicy.matches(other, comment) {
            other.foreignCommentIds.insert(comment.id)
            try? await self.outboxRepository.save(other)
        }
    }

    /// Sends every due item of `orgId`; concurrent calls for one org are
    /// skipped. A caller that outlives its session names the `session` it
    /// belongs to; nothing goes out once that one ended.
    public func drain(orgId: String, session: SessionEpoch.Token? = nil) async {
        guard self.drains[orgId] == nil else { return }
        // Captured here, not inside the task: a logout between this call and
        // the task's first line must still count as "after the start".
        let epoch = session ?? self.sessionEpoch.current
        let task = Task { [self] in await self.runDrain(orgId: orgId, epoch: epoch) }
        self.drains[orgId] = task
        await task.value
        if self.drains[orgId] == task {
            self.drains[orgId] = nil
        }
    }

    /// Cancels every running drain and waits for it. A logout step between
    /// the epoch advance and the tenant wipe: once this returns, no drain of
    /// the previous session can still post a message or write an outbox row.
    public func reset() async {
        let running = Array(self.drains.values)
        self.drains.removeAll()
        for task in running {
            task.cancel()
        }
        for task in running {
            await task.value
        }
    }

    private func runDrain(orgId: String, epoch: SessionEpoch.Token) async {
        guard self.sessionEpoch.isCurrent(epoch) else { return }
        await self.recoverInterrupted(orgId: orgId)
        while self.sessionEpoch.isCurrent(epoch), Task.isCancelled == false,
              let next = await self.nextDue(orgId: orgId) {
            await self.deliver(next, epoch: epoch)
        }
    }

    private func recoverInterrupted(orgId: String) async {
        guard let items = try? await self.outboxRepository.all(forOrgId: orgId) else { return }
        for item in BlubberOutboxPolicy.recoverInterrupted(items, now: self.now()) {
            try? await self.outboxRepository.save(item)
        }
    }

    private func nextDue(orgId: String) async -> BlubberOutboxItem? {
        guard let items = try? await self.outboxRepository.all(forOrgId: orgId) else { return nil }
        return BlubberOutboxPolicy.nextToSend(items, now: self.now())
    }

    private func deliver(_ item: BlubberOutboxItem, epoch: SessionEpoch.Token) async {
        var sending = item
        sending.state = .sending
        try? await self.outboxRepository.save(sending)
        do {
            if item.attempt > 0, let duplicate = try await self.duplicate(of: item, epoch: epoch) {
                guard self.sessionEpoch.isCurrent(epoch) else { return }
                await self.settle(item, as: duplicate)
                try? await self.outboxRepository.remove(id: item.id, orgId: item.orgId)
                try? await self.commentRepository.upsertAll([duplicate])
                return
            }
            let comment = try await self.post(item, epoch: epoch)
            // Signed out while the request ran: the rows are about to be
            // wiped, and a write after the wipe would outlive it.
            guard self.sessionEpoch.isCurrent(epoch) else { return }
            try await self.commentRepository.upsertAll([comment])
            await self.settle(item, as: comment)
            try await self.outboxRepository.remove(id: item.id, orgId: item.orgId)
        } catch where self.sessionEpoch.isCurrent(epoch) == false {
            return
        } catch let error as JsonApiError {
            await self.fail(sending, status: error.status)
        } catch {
            await self.fail(sending, status: nil)
        }
    }

    /// The comment an earlier attempt already created, if only its answer was
    /// lost. Asks the server when the local copy does not know it; without an
    /// answer this throws and the retry waits, because the API has no
    /// idempotency key and would post the message twice.
    private func duplicate(of item: BlubberOutboxItem, epoch: SessionEpoch.Token) async throws -> BlubberComment? {
        let client = try await self.clientProvider(item.orgId)
        try self.sessionEpoch.check(epoch)
        let offset = await client.serverClockOffset
        let earliest = BlubberOutboxPolicy.earliestCopy(of: item, now: self.now(), clockOffset: offset ?? 0)
        let stored = await (try? self.commentRepository.all(threadId: item.threadId, orgId: item.orgId)) ?? []
        if let known = BlubberOutboxPolicy.duplicate(of: item, in: stored, notBefore: earliest) { return known }
        // Without an answer so far the server clock is unknown: ask for more
        // and decide with the offset this answer brings.
        let margin = offset == nil ? Self.unknownClockMargin : BlubberChannelSyncEngine.overlap
        let comments = try await ServerProblemHold.silently {
            try await client.blubberComments(
                threadId: item.threadId, orgId: item.orgId, since: earliest.addingTimeInterval(-margin)
            )
        }
        let measured = await client.serverClockOffset ?? 0
        return BlubberOutboxPolicy.duplicate(
            of: item,
            in: comments,
            notBefore: BlubberOutboxPolicy.earliestCopy(of: item, now: self.now(), clockOffset: measured)
        )
    }

    private func post(_ item: BlubberOutboxItem, epoch: SessionEpoch.Token) async throws -> BlubberComment {
        let client = try await self.clientProvider(item.orgId)
        // Last point before the request: after a logout, or once `reset()`
        // cancelled the drain, the message must not go out under the old
        // session.
        try self.sessionEpoch.check(epoch)
        try Task.checkCancellation()
        let body = JsonApiWriteBody(type: BlubberCommentResource.type, attributes: ["content": .string(item.content)])
        let path = "blubber-threads/\(item.threadId)/comments"
        // The worker tries again by itself, and a final failure stays on the
        // message: nothing the person has to be told on top.
        let document = try await ServerProblemHold.silently {
            try await client.post(BlubberCommentResource.self, body: body, at: path)
        }
        guard case let .single(resource) = document.data else {
            throw JsonApiError(status: -1, code: "decode", title: "Unexpected collection", detail: nil)
        }
        return BlubberComment.from(resource, orgId: item.orgId, threadId: item.threadId, authorNames: [:])
    }

    /// Not for an item discarded while its request ran.
    private func fail(_ item: BlubberOutboxItem, status: Int?) async {
        let queued = await (try? self.outboxRepository.all(forOrgId: item.orgId)) ?? []
        guard queued.contains(where: { $0.id == item.id }) else { return }
        let next = BlubberOutboxPolicy.afterFailure(item, status: status, now: self.now(), jitter: self.jitter())
        try? await self.outboxRepository.save(next)
    }
}
