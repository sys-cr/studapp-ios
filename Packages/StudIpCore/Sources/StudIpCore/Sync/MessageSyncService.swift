//
//  MessageSyncService.swift
//  StudIpCore / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Shared sync path for all callers that want to fetch messages
//  from the server. Mirrors ``AnnouncementSyncService`` and
//  ``EventSyncService`` so the three home-cover widgets pull through
//  the same architecture.
//
//  Current callers:
//
//    - ``MessagesViewModel`` (inbox tab – pull-to-refresh,
//      initial load).
//    - ``HomeCoverViewModel`` (top-N unread widget on the overview).
//
//  Responsibilities:
//
//    - `syncAggregated(orgId:)` – pulls
//      `users/{me}/inbox` + `users/{me}/outbox` in parallel and
//      upserts the merged result into the repository. Outbox is
//      best-effort; an older Stud.IP setup without an outbox route
//      stays in the cached state instead of breaking the inbox.
//      Errors are logged, never propagated – the same gentle-degrade
//      policy the announcements service uses.
//
//    - `currentUserId()` – exposes the JSON:API `users/me` resolution
//      so the caller can persist the logged-in user's ID. The inbox
//      view filter (inbox / sent / unread) depends on this value;
//      pulling it once per sync keeps the service self-contained.
//
//  Architecture: closure-wrap pattern like
//  ``FileRefSyncService`` / ``AnnouncementSyncService`` – the
//  service only knows ``JsonApiClient`` from `StudIpCore`, not the
//  `JsonApiClientFactory` from `StudIpPlatform`. Platform-neutral.
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// Fetches inbox and outbox messages for an organization and upserts them into the local cache.
public actor MessageSyncService {
    // MARK: - Dependencies

    private let clientProvider: @Sendable (String) async throws -> JsonApiClient
    private let repository: any MessageRepository
    /// Optional delta-sync tracker. When supplied, `syncAggregated`
    /// reads the previous `lastSuccessAt` stamp and passes it as
    /// `?filter[updated_since]=…` to Stud.IP – only new / modified
    /// messages come back. `nil` opts the service out of delta
    /// tracking (older test fixtures).
    private let syncOperationRepository: (any SyncOperationRepository)?
    /// Clock injection for deterministic test stamps.
    private let now: @Sendable () -> Date
    /// Session generation; a run started before a logout persists nothing.
    private let sessionEpoch: SessionEpoch

    /// In-flight sync tasks per orgId. Concurrent callers join the
    /// same run; the Task value carries the `Result` back to all
    /// awaiters.
    private var inFlightSyncTasks: [String: Task<Result, Never>] = [:]

    /// Cooldown bookkeeping – see ``EventSyncService.lastSuccessfulSyncAt``.
    /// Keeping the last `Result` alongside the timestamp so a
    /// cooldown-skip can still hand the caller a populated
    /// `currentUserId` (the inbox tab uses it for the inbox/sent
    /// filter even when no fresh fetch ran).
    private var lastSuccessfulSyncAt: [String: Date] = [:]
    private var lastResults: [String: Result] = [:]
    private static let cooldownSeconds: TimeInterval = 60

    /// Page size of the mailbox routes; also the run of already-known rows
    /// that ends a refresh early.
    /// The mailbox page size derived from the organisation's: a message row
    /// carries its full HTML body, so a page of two hundred is megabytes.
    /// A server can fail such a request with 500 after many seconds, while
    /// thirty rows arrive quickly.
    private func mailboxPageSize(of organisationPageSize: Int) -> Int {
        min(organisationPageSize, Self.mailboxPageSizeCeiling)
    }

    /// Upper bound for the mailbox routes, see ``pullMessages(from:client:orgId:filters:known:now:toleratesAbsence:)``.
    private static let mailboxPageSizeCeiling = 30

    /// Mail younger than this is always walked on a refresh, even past a page
    /// of known rows, so a message read on the web loses its unread badge in
    /// the app without waiting for the weekly full fetch. Reading happens on
    /// recent mail, and the recent pages are cheap.
    static let mailboxReadStateWindow: TimeInterval = 14 * 24 * 60 * 60

    /// Whether a page allows the refresh to stop: nothing on it is new,
    /// nothing changed its read state, and it already reaches past the
    /// recent window. Older read-state changes surface with the weekly full
    /// fetch.
    static func pageIsSettled(_ page: [MessageResource], known: [String: Bool], now: Date) -> Bool {
        let unchanged = page.allSatisfy { known[$0.id] == $0.isRead }
        let oldest = page.map(\.mkdate).min() ?? now
        return unchanged && now.timeIntervalSince(oldest) >= self.mailboxReadStateWindow
    }

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "core.sync.messages"
    )

    // MARK: - Init

    /// Creates the service; pass a sync-operation repository to enable delta sync.
    public init(
        clientProvider: @Sendable @escaping (String) async throws -> JsonApiClient,
        repository: any MessageRepository,
        syncOperationRepository: (any SyncOperationRepository)? = nil,
        now: @Sendable @escaping () -> Date = { Date() },
        sessionEpoch: SessionEpoch = .shared
    ) {
        self.clientProvider = clientProvider
        self.repository = repository
        self.syncOperationRepository = syncOperationRepository
        self.now = now
        self.sessionEpoch = sessionEpoch
    }

    // MARK: - Result

    /// What the sync delivered. The caller can ignore this when only
    /// the cache-side effect matters; the inbox view uses
    /// `currentUserId` to decide between inbox / sent / unread.
    public struct Result: Sendable, Equatable {
        /// Stud.IP ID of the logged-in user, if it could be resolved.
        public let currentUserId: String?
        /// Number of messages fetched in this sync.
        public let messageCount: Int
        /// The mailbox was not read completely (server not reached, a
        /// branch or the store failed), so an empty cache does not mean
        /// "no messages".
        public let failed: Bool
        /// Creates a sync result.
        public init(currentUserId: String?, messageCount: Int, failed: Bool = false) {
            self.currentUserId = currentUserId
            self.messageCount = messageCount
            self.failed = failed
        }
    }

    // MARK: - Public sync entry point

    /// Aggregates messages across inbox + outbox of the logged-in user.
    /// Best-effort: errors are logged, never thrown. Safe to call
    /// repeatedly; the repository `upsertAll` is last-write-wins.
    ///
    /// Delta sync: when a `SyncOperationRepository` is wired,
    /// `?filter[updated_since]=<ISO8601>` is set so only changed
    /// messages come back. At least daily (see ``FullSyncPolicy``) it
    /// fetches everything and, when both branches succeeded, removes
    /// messages deleted on the server.
    @discardableResult
    public func syncAggregated(orgId: String, force: Bool = false) async -> Result {
        if !force,
           FullSyncPolicy.isCoolingDown(
               since: self.lastSuccessfulSyncAt[orgId], now: self.now(), seconds: Self.cooldownSeconds
           ),
           let cached = self.lastResults[orgId] {
            BootTimeline.shared.event(
                BootPhase.syncMessage, info: "cooldown-skip"
            )
            return cached
        }
        if let existing = self.inFlightSyncTasks[orgId] {
            BootTimeline.shared.event(
                BootPhase.syncMessage, info: "joined-in-flight"
            )
            return await existing.value
        }
        // Captured here, not inside the task: a logout between this call
        // and the task's first line must still count as "after the start".
        let epoch = self.sessionEpoch.current
        let task = Task<Result, Never> { [self] in
            await self.runAggregatedSync(orgId: orgId, epoch: epoch)
        }
        self.inFlightSyncTasks[orgId] = task
        let result = await task.value
        if self.inFlightSyncTasks[orgId] == task {
            self.inFlightSyncTasks[orgId] = nil
        }
        return result
    }

    /// Cancels every in-flight run and forgets the cached results. A logout
    /// step that runs after the session epoch advanced and before the tenant
    /// wipe: awaiting the cancelled runs means none of them can still write
    /// once the store is empty, and a re-login within the cooldown gets a
    /// fresh pull instead of the previous account's `currentUserId`.
    public func reset() async {
        let running = Array(self.inFlightSyncTasks.values)
        self.inFlightSyncTasks.removeAll()
        self.lastSuccessfulSyncAt.removeAll()
        self.lastResults.removeAll()
        for task in running {
            task.cancel()
        }
        for task in running {
            _ = await task.value
        }
        self.lastSuccessfulSyncAt.removeAll()
        self.lastResults.removeAll()
    }

    /// Fetches a single message's full content **live** from Stud.IP and
    /// returns it without persisting anything. Used by the message detail
    /// view to render the body on demand – bodies are never cached locally
    /// (privacy: data minimisation). Returns `nil` if the server does not
    /// hand back a single resource.
    public func fetchFullMessage(id: String, orgId: String) async throws -> Message? {
        let client = try await self.clientProvider(orgId)
        let document = try await client.fetch(MessageResource.self, at: "messages/\(id)")
        guard case let .single(resource) = document.data else { return nil }
        return Message.from(resource: resource, orgId: orgId)
    }

    private func runAggregatedSync(orgId: String, epoch: SessionEpoch.Token) async -> Result {
        let timelineToken = BootTimeline.shared.beginInterval(BootPhase.syncMessage)
        defer { BootTimeline.shared.endInterval(timelineToken) }

        let runStartedAt = self.now()
        let prior = await self.priorOperation(orgId: orgId)
        let deltaRejected = await SyncCapabilityStore.shared.isUpdatedSinceRejected(orgId: orgId, resource: .messages)
        let filters = DeltaSyncFilter.filters(forStamp: FullSyncPolicy.deltaStamp(
            prior: prior,
            now: runStartedAt,
            deltaRejected: deltaRejected,
            interval: FullSyncPolicy.mailboxFullFetchInterval
        ))

        let client: JsonApiClient
        do {
            client = try await self.clientProvider(orgId)
        } catch {
            Self.logger.error(
                """
                Message sync failed (client): orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return Result(currentUserId: nil, messageCount: 0, failed: true)
        }

        let userId: String
        do {
            userId = try await client.currentUserId()
        } catch {
            Self.logger.error(
                """
                Message sync failed (userId): orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return Result(currentUserId: nil, messageCount: 0, failed: true)
        }

        // Once a day the run pages everything, so messages deleted on the
        // server disappear locally too; in between a refresh may stop early.
        let mayStopEarly = FullSyncPolicy.fullFetchDue(
            prior: prior,
            now: runStartedAt,
            interval: FullSyncPolicy.mailboxFullFetchInterval
        ) == false
        // Read state per cached message: a page stops the run only when
        // nothing on it is new *and* nothing changed its read state.
        let known: [String: Bool] = await mayStopEarly
            ? Dictionary(
                ((try? self.repository.all(forOrgId: orgId)) ?? []).map { ($0.id, $0.isRead) },
                uniquingKeysWith: { first, _ in first }
            )
            : [:]
        var batch = await self.aggregateBranches(
            client: client, userId: userId, orgId: orgId, filters: filters, known: known, now: runStartedAt
        )
        var wasFullFetch = filters.isEmpty && batch.stoppedEarly == false

        let rejected = await SyncCapabilityStore.shared.isUpdatedSinceRejected(
            orgId: orgId, resource: .messages
        )
        if rejected, !filters.isEmpty {
            Self.logger.notice(
                "Message sync retry without updated_since: orgId=\(orgId, privacy: .private(mask: .hash))"
            )
            batch = await self.aggregateBranches(
                client: client, userId: userId, orgId: orgId, filters: [:], known: known, now: runStartedAt
            )
            wasFullFetch = batch.stoppedEarly == false
        }

        Self.logger.info(
            """
            Message sync done: orgId=\(orgId, privacy: .private(mask: .hash)) \
            totalCount=\(batch.resources.count, privacy: .public) \
            failed=\(batch.failed, privacy: .public) \
            full=\(wasFullFetch, privacy: .public)
            """
        )

        let stored = await self.store(
            batch,
            userId: userId,
            orgId: orgId,
            prior: prior,
            startedAt: runStartedAt,
            wasFullFetch: wasFullFetch,
            epoch: epoch
        )
        let result = Result(currentUserId: userId, messageCount: batch.resources.count, failed: stored == false)
        // A stale run hands its caller nothing of the previous account.
        guard self.sessionEpoch.isCurrent(epoch) else {
            return Result(currentUserId: nil, messageCount: 0, failed: true)
        }
        if stored {
            self.lastSuccessfulSyncAt[orgId] = runStartedAt
            self.lastResults[orgId] = result
        }
        return result
    }

    /// Branch results of one aggregation run.
    private struct BranchBatch {
        var resources: [MessageResource]
        var failed: Bool
        /// A page brought nothing new, so the run stopped before the end.
        /// The result is then a partial view and must never reconcile.
        var stoppedEarly = false
        /// The outbox route answered 403/404. Tolerated – old installs lack
        /// it – but its rows were not seen, so a reconcile must keep them.
        var outboxAbsent = false
        /// Display names of the senders, by user ID, from the pages'
        /// `included` users (`?include=sender`).
        var senderNames: [String: String] = [:]
    }

    /// Writes a batch. A complete full fetch replaces the org's rows;
    /// anything else only upserts. Returns `true` when every branch
    /// succeeded and the delta watermark advanced.
    private func store(
        _ batch: BranchBatch,
        userId: String,
        orgId: String,
        prior: SyncOperation?,
        startedAt: Date,
        wasFullFetch: Bool,
        epoch: SessionEpoch.Token
    ) async -> Bool {
        let domain = batch.resources.map { resource in
            Message.from(
                resource: resource,
                orgId: orgId,
                senderName: resource.senderId.flatMap { batch.senderNames[$0] }
            )
        }
        do {
            // Signed out while the pull ran: these rows belong to the
            // previous account and must not outlive the wipe.
            try self.sessionEpoch.check(epoch)
            if FullSyncPolicy.mayReconcile(wasFullFetch: wasFullFetch, anyBranchFailed: batch.failed) {
                // Only what a 200 answered is reconciled: a 403/404 on the
                // outbox (transient, or a route the install lacks) says
                // nothing about the sent messages, so they stay.
                let unseenSent = batch.outboxAbsent
                    ? try await self.repository.all(forOrgId: orgId).filter { $0.senderId == userId }
                    : []
                let returned = Set(domain.map(\.id))
                try await self.repository.reconcileAll(
                    domain + unseenSent.filter { returned.contains($0.id) == false },
                    orgId: orgId
                )
            } else {
                try await self.repository.upsertAll(domain)
            }
        } catch {
            Self.logger.error(
                "Message sync store failed: orgId=\(orgId, privacy: .private(mask: .hash)) error=\(String(describing: error), privacy: .private(mask: .hash))"
            )
            return false
        }
        guard batch.failed == false else {
            Self.logger.notice(
                "Message sync: branch failure(s) – delta watermark NOT advanced: orgId=\(orgId, privacy: .private(mask: .hash))"
            )
            return false
        }
        guard self.sessionEpoch.isCurrent(epoch) else { return false }
        try? await self.syncOperationRepository?.upsert(FullSyncPolicy.completedOperation(
            prior: prior, orgId: orgId, resource: .messages, startedAt: startedAt, wasFullFetch: wasFullFetch
        ))
        return true
    }

    private func aggregateBranches(
        client: JsonApiClient,
        userId: String,
        orgId: String,
        filters: [String: String],
        known: [String: Bool],
        now: Date
    ) async -> BranchBatch {
        // Stud.IP 6.2 – listing routes:
        //   `GET /users/{id}/inbox`  – received messages
        //   `GET /users/{id}/outbox` – sent messages (absent on older installs)
        async let inbox = self.pullMessages(
            from: "users/\(userId)/inbox",
            client: client,
            orgId: orgId,
            filters: filters,
            known: known,
            now: now
        )
        async let outbox = self.pullMessages(
            from: "users/\(userId)/outbox",
            client: client,
            orgId: orgId,
            filters: filters,
            known: known,
            now: now,
            toleratesAbsence: true
        )
        let received = await inbox
        let sent = await outbox
        return BranchBatch(
            resources: received.resources + sent.resources,
            failed: received.failed || sent.failed,
            stoppedEarly: received.stoppedEarly || sent.stoppedEarly,
            outboxAbsent: sent.outboxAbsent,
            senderNames: received.senderNames.merging(sent.senderNames) { first, _ in first }
        )
    }

    // MARK: - Delta-sync helpers

    private func priorOperation(orgId: String) async -> SyncOperation? {
        try? await self.syncOperationRepository?.find(orgId: orgId, resource: .messages)
    }

    // MARK: - Aggregation helper

    /// Pulls messages from a single path. Never throws – errors are logged
    /// and reported as `failed` so a single failing branch does not tank
    /// the other one, and a partial result never deletes cached rows.
    ///
    /// - Parameter toleratesAbsence: when `true`, HTTP 404 / 403 means the
    ///   route does not exist on this server; the branch is empty but not
    ///   failed.
    private func pullMessages(
        from path: String,
        client: JsonApiClient,
        orgId: String,
        filters: [String: String],
        known: [String: Bool],
        now: Date,
        toleratesAbsence: Bool = false
    ) async -> BranchBatch {
        let attemptedPageSize = await self.mailboxPageSize(of: client.pageSize())
        // A refused page size is asked again below; only the last refusal
        // is a problem for the person.
        let hold = ServerProblemHold()
        do {
            let (resources, senderNames, stoppedEarly) = try await hold.during {
                try await Self.mailboxPages(
                    at: path, client: client, filters: filters, pageSize: attemptedPageSize, known: known, now: now
                )
            }
            Self.logger.info(
                "Message sync branch: path=\(path, privacy: .private(mask: .hash)) count=\(resources.count, privacy: .public)"
            )
            return BranchBatch(
                resources: resources, failed: false, stoppedEarly: stoppedEarly, senderNames: senderNames
            )
        } catch {
            // A 400 can come from the page size or from the `updated_since`
            // filter, and the status alone does not say which. So the larger
            // page size is retracted first; only if the documented one fails
            // too is it the filter.
            // Both branches are in the air at once, so only one of them gets
            // `true` from the demotion – the other asked with the same size
            // and is just as entitled to a retry. Without the second check it
            // would fail outright and the run would lose a whole mailbox.
            let lowered = await client.demotePageSize(after: error)
            // Compare against the capped value, not the organisation's: the
            // mailbox asks for less than the client offers, so an uncapped
            // comparison would always report a change and repeat forever.
            let sizeChangedMeanwhile = await self.mailboxPageSize(of: client.pageSize()) != attemptedPageSize
            if lowered || sizeChangedMeanwhile {
                Self.logger.notice(
                    "Mailbox refused page[limit]=\(attemptedPageSize, privacy: .public) – repeating the branch"
                )
                return await self.pullMessages(
                    from: path,
                    client: client,
                    orgId: orgId,
                    filters: filters,
                    known: known,
                    now: now,
                    toleratesAbsence: toleratesAbsence
                )
            }
            await hold.release()
            if DeltaSyncFilter.isUpdatedSinceRejection(error) {
                await SyncCapabilityStore.shared.markUpdatedSinceRejected(
                    orgId: orgId, resource: .messages
                )
            }
            if toleratesAbsence, let apiError = error as? JsonApiError, [403, 404].contains(apiError.status) {
                Self.logger.notice(
                    "Message sync branch absent (tolerated): path=\(path, privacy: .private(mask: .hash)) status=\(apiError.status, privacy: .public)"
                )
                return BranchBatch(resources: [], failed: false, outboxAbsent: true)
            }
            Self.logger.error(
                "Message sync branch failed: path=\(path, privacy: .private(mask: .hash)) error=\(String(describing: error), privacy: .private(mask: .hash))"
            )
            return BranchBatch(resources: [], failed: true)
        }
    }

    /// The rows of one mailbox route, newest pages first, the senders'
    /// display names by user ID, and whether the walk ended before the end of
    /// the mailbox.
    private static func mailboxPages(
        at path: String,
        client: JsonApiClient,
        filters: [String: String],
        pageSize: Int,
        known: [String: Bool],
        now: Date
    ) async throws -> (resources: [MessageResource], senderNames: [String: String], stoppedEarly: Bool) {
        try await RateLimitRetry.standard.run {
            var resources: [MessageResource] = []
            var senderNames: [String: String] = [:]
            var stoppedEarly = false
            // Stud.IP rejects `filter[updated_since]` on the mailbox routes,
            // so a refresh would otherwise page the whole mailbox every time.
            // A page that carries only cached rows means the server has
            // nothing newer here; with the usual newest-first order that ends
            // the run after one page. An unknown order just pages on as before.
            var newestFirst: Bool?
            // The sender comes as a relationship; its name only arrives
            // with `include=sender` in the compound document.
            do {
                try await client.walkPages(
                    MessageResource.self, at: path, filters: filters, includes: ["sender"], pageSize: pageSize
                ) { page, included in
                    resources.append(contentsOf: page)
                    senderNames.merge(Self.userNames(in: included)) { first, _ in first }
                    // Only a newest-first route may end early: on an ascending
                    // one the first page is the oldest mail and would stop the
                    // run before the new messages. The first page shows which.
                    if newestFirst == nil, let first = page.first, let last = page.last {
                        newestFirst = first.mkdate >= last.mkdate
                    }
                    stoppedEarly = page.isEmpty == false && newestFirst == true
                        && Self.pageIsSettled(page, known: known, now: now)
                    return stoppedEarly == false
                }
            } catch JsonApiError.incompletePaging {
                // The rows are new mail all the same, only not the whole
                // mailbox.
                stoppedEarly = true
            }
            // A cancelled walk ends between two pages without an error; the
            // rows so far are not the whole mailbox.
            try Task.checkCancellation()
            return (resources, senderNames, stoppedEarly)
        }
    }

    /// `formatted-name` of every included `users` resource, by ID.
    static func userNames(in included: [AnyJsonApiResource]) -> [String: String] {
        var names: [String: String] = [:]
        for resource in included where resource.type == "users" {
            if case let .string(name)? = resource.rawAttributes["formatted-name"], name.isEmpty == false {
                names[resource.id] = name
            }
        }
        return names
    }
}
