// AnnouncementSyncService.swift
// StudIpCore / Sync
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Shared sync path for **all** call sites that want to fetch
// announcements from the server. Replaces the per-view-model
// duplication that the `AnnouncementsViewModel.syncAggregated`
// comment had flagged ("refactor to a shared service once a third
// caller appears"). Current callers:
// - `AnnouncementsViewModel` – global tab + per-course tab.
// - `HomeCoverViewModel` – top-N news widget on the overview.
// Responsibilities:
// - `syncAggregated(orgId:)` – pulls `users/{me}/news` (personal),
// `studip/news` (system-wide start-page announcements) plus
// `courses/{id}/news` for every enrolled course in parallel
// (TaskGroup, 6-way concurrency). Errors per branch are logged
// but never propagated – a single 403-forbidden course must
// not tank the rest of the aggregation; the global branch also
// tolerates a missing route. Result is upserted into the repository.
// - `syncSingleCourse(seminarId:orgId:)` – single-course fetch;
// errors propagate so the caller can render an error state.
// Architecture: closure-wrap pattern like ``FileRefSyncService``
// the service only knows `JsonApiClient` from `StudIpCore`, not the
// `JsonApiClientFactory` from `StudIpPlatform`. This keeps `StudIpCore`
// platform-neutral.

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// Fetches personal, global and per-course announcements and upserts them into the local cache.
public actor AnnouncementSyncService {
    // MARK: - Dependencies

    private let clientProvider: @Sendable (String) async throws -> JsonApiClient
    private let repository: any AnnouncementRepository
    /// Optional delta-sync tracker. When supplied, `syncAggregated`
    /// reads the previous `lastSuccessAt` stamp and passes it as
    /// `?filter[updated_since]=…` to Stud.IP – only new / modified
    /// announcements come back. `nil` opts the service out of delta
    /// tracking (used by older test fixtures that pre-date ).
    private let syncOperationRepository: (any SyncOperationRepository)?
    /// Clock injection. Lets tests stamp deterministic timestamps.
    private let now: @Sendable () -> Date
    /// Session generation; a run started before a logout persists nothing.
    private let sessionEpoch: SessionEpoch

    /// In-flight sync tasks per orgId. Lets concurrent callers join a
    /// single run instead of duplicating network work.
    private var inFlightSyncTasks: [String: Task<Void, Never>] = [:]

    /// Separate in-flight tracker for ``syncUserFeedOnly``. Kept apart
    /// from ``inFlightSyncTasks`` because the user-feed pull and the
    /// full aggregation have different result scopes – a caller asking
    /// for the full aggregation must not join an in-flight user-feed
    /// run and silently miss the per-course branches.
    private var inFlightUserFeedTasks: [String: Task<Void, Never>] = [:]

    /// Timestamp of the last successful ``syncUserFeedOnly`` per orgId.
    /// Used by a short cooldown gate (``userFeedCooldownSeconds``) that
    /// collapses near-simultaneous double-fires from MainTabView fanout
    /// + HomeCoverViewModel.loadAnnouncements – both call
    /// `syncUserFeedOnly` and arrive ~220 ms apart on cold start, too far for in-flight dedup. 5 s catches the
    /// burst, short enough that later legitimate triggers (scenePhase,
    /// tab switch) still run.
    private var lastUserFeedSuccessAt: [String: Date] = [:]
    private static let userFeedCooldownSeconds: TimeInterval = 5

    /// Cooldown bookkeeping – see ``EventSyncService.lastSuccessfulSyncAt``.
    /// **Only `syncAggregated` reads / writes this**: ``syncUserFeedOnly``
    /// is cheap enough (one HTTP request) that we don't gate it; more
    /// importantly, a successful user-feed run on the home cover must
    /// not cooldown-skip the full aggregation when the user then opens
    /// the events or announcements tab seconds later.
    private var lastSuccessfulSyncAt: [String: Date] = [:]
    private static let cooldownSeconds: TimeInterval = 60

    /// Max in-flight per-course pulls during aggregation. Stud.IP's
    /// default `Connection: keep-alive` allows a few parallel requests
    /// per client; 6 is a friendly compromise between throughput and
    /// load on the institution's server.
    private static let aggregationConcurrency = 6

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "core.sync.announcements"
    )

    // MARK: - Init

    /// Creates the service; pass a sync-operation repository to enable delta sync.
    public init(
        clientProvider: @Sendable @escaping (String) async throws -> JsonApiClient,
        repository: any AnnouncementRepository,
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

    // MARK: - Public sync entry points

    /// Aggregates news across the user's enrolled courses + the global
    /// `users/{me}/news` feed. Best-effort: errors per branch are
    /// logged but not thrown. Safe to call repeatedly; the repository
    /// `upsertAll` is last-write-wins.
    /// Delta sync: when a `SyncOperationRepository` is supplied at
    /// init time, the call reads the previous `lastSuccessAt` stamp
    /// and forwards it as `?filter[updated_since]=<ISO8601>` so
    /// Stud.IP only returns new / modified announcements. At least daily
    /// (see ``FullSyncPolicy``) it fetches everything and, when every
    /// branch succeeded, removes announcements deleted on the server.
    public func syncAggregated(orgId: String, force: Bool = false) async {
        if !force,
           FullSyncPolicy.isCoolingDown(
               since: self.lastSuccessfulSyncAt[orgId], now: self.now(), seconds: Self.cooldownSeconds
           ) {
            BootTimeline.shared.event(
                BootPhase.syncAnnouncement, info: "cooldown-skip"
            )
            return
        }
        if let existing = self.inFlightSyncTasks[orgId] {
            BootTimeline.shared.event(
                BootPhase.syncAnnouncement, info: "joined-in-flight"
            )
            await existing.value
            return
        }
        // Captured at the call: a logout before the task starts still counts.
        let epoch = self.sessionEpoch.current
        let task = Task<Void, Never> { [self] in
            await self.runAggregatedSync(orgId: orgId, force: force, epoch: epoch)
        }
        self.inFlightSyncTasks[orgId] = task
        await task.value
        if self.inFlightSyncTasks[orgId] == task {
            self.inFlightSyncTasks[orgId] = nil
        }
    }

    /// Cold-start-friendly entry point that pulls **only**
    /// `users/{me}/news`. Skips the per-course fan-out (one request
    /// per course) so the home cover's news widget can populate
    /// without the full sync.event-style cascade. On cold start,
    /// `sync.announcement` is dominated by per-course pulls returning ≤ 3 news each – the user-feed
    /// alone covers the global announcements that drive the widget.
    ///
    /// Does **not** participate in `syncAggregated`'s cooldown so
    /// a follow-up tab visit triggering the full aggregation still
    /// runs. Has its own in-flight dedup keyed by orgId.
    ///
    /// `MainTabView.onAppear`'s fanout and `HomeCoverViewModel.loadAnnouncements`
    /// both call this; service-level dedup collapses the two into a
    /// single network round-trip.
    public func syncUserFeedOnly(orgId: String, force: Bool = false) async {
        // Short cooldown collapses MainTabView fanout + HomeCoverViewModel
        // double-fires that arrive too far apart for in-flight dedup
        // (first run already finished by the time the second starts).
        // Pull-to-refresh passes `force: true` and bypasses the gate.
        if !force,
           FullSyncPolicy.isCoolingDown(
               since: self.lastUserFeedSuccessAt[orgId], now: self.now(), seconds: Self.userFeedCooldownSeconds
           ) {
            BootTimeline.shared.event(
                BootPhase.syncAnnouncement, info: "userOnly cooldown-skip"
            )
            return
        }
        if let existing = self.inFlightUserFeedTasks[orgId] {
            BootTimeline.shared.event(
                BootPhase.syncAnnouncement, info: "userOnly joined-in-flight"
            )
            await existing.value
            return
        }
        let epoch = self.sessionEpoch.current
        let task = Task<Void, Never> { [self] in
            await self.runUserFeedOnlySync(orgId: orgId, epoch: epoch)
        }
        self.inFlightUserFeedTasks[orgId] = task
        await task.value
        if self.inFlightUserFeedTasks[orgId] == task {
            self.inFlightUserFeedTasks[orgId] = nil
        }
    }

    private func runUserFeedOnlySync(orgId: String, epoch: SessionEpoch.Token) async {
        let timelineToken = BootTimeline.shared.beginInterval(
            BootPhase.syncAnnouncement, info: "userOnly"
        )
        defer { BootTimeline.shared.endInterval(timelineToken) }

        let client: JsonApiClient
        do {
            client = try await self.clientProvider(orgId)
        } catch {
            Self.logger.error(
                """
                News user-feed failed (client): orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return
        }
        let userId: String
        do {
            userId = try await client.currentUserId()
        } catch {
            Self.logger.error(
                """
                News user-feed failed (userId): orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return
        }
        // No delta filter – user feed is small (≤ 50 items) and the
        // delta state belongs to the full aggregation. Mixing would
        // poison the sync-operation stamp.
        //
        // Pull the personal feed and the system-wide `studip/news` feed
        // in parallel so the home widget surfaces institution-wide
        // announcements too (not just course + personal). The global
        // branch tolerates a missing route (404/403).
        async let userFeed = self.pullAnnouncements(
            from: "users/\(userId)/news",
            seminarId: nil,
            client: client,
            orgId: orgId,
            filters: [:]
        )
        async let globalFeed = self.pullAnnouncements(
            from: "studip/news",
            seminarId: nil,
            client: client,
            orgId: orgId,
            filters: [:],
            toleratesAbsence: true
        )
        let collected = await Announcement.mergingAssignments(userFeed.announcements + globalFeed.announcements)
        Self.logger.info(
            "News user-feed done: orgId=\(orgId, privacy: .private(mask: .hash)) count=\(collected.count, privacy: .public)"
        )
        do {
            // Signed out meanwhile: the rows belong to the previous account.
            try self.sessionEpoch.check(epoch)
            try await self.repository.upsertAll(collected)
            // Stamp the cooldown gate only after the upsert succeeded
            // – a failed userOnly run should not block the next retry.
            self.lastUserFeedSuccessAt[orgId] = self.now()
        } catch {
            Self.logger.error(
                """
                News user-feed upsert failed: orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
        }
    }

    private func runAggregatedSync(orgId: String, force: Bool = false, epoch: SessionEpoch.Token) async {
        let timelineToken = BootTimeline.shared.beginInterval(BootPhase.syncAnnouncement)
        defer { BootTimeline.shared.endInterval(timelineToken) }

        // Capture the stamp **before** the network call so the next
        // run does not miss items that arrive between the request's
        // start and end.
        let runStartedAt = self.now()
        // A forced run (pull-to-refresh) and a due daily run do a **full**
        // fetch; only a complete full fetch may drop rows deleted on the server.
        let prior = await self.priorOperation(orgId: orgId)
        let deltaRejected = await SyncCapabilityStore.shared.isUpdatedSinceRejected(orgId: orgId, resource: .news)
        let filters = DeltaSyncFilter.filters(forStamp: FullSyncPolicy.deltaStamp(
            prior: prior, now: runStartedAt, deltaRejected: deltaRejected, force: force
        ))

        let client: JsonApiClient
        do {
            client = try await self.clientProvider(orgId)
        } catch {
            Self.logger.error(
                """
                News aggregation failed (client): orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return
        }

        let userId: String
        do {
            userId = try await client.currentUserId()
        } catch {
            Self.logger.error(
                """
                News aggregation failed (userId): orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return
        }

        var result = await self.aggregateBranches(
            client: client, userId: userId, orgId: orgId, filters: filters
        )
        var wasFullFetch = filters.isEmpty

        let rejected = await SyncCapabilityStore.shared.isUpdatedSinceRejected(
            orgId: orgId, resource: .news
        )
        if rejected, !filters.isEmpty {
            Self.logger.notice(
                "News aggregation retry without updated_since: orgId=\(orgId, privacy: .private(mask: .hash))"
            )
            result = await self.aggregateBranches(
                client: client, userId: userId, orgId: orgId, filters: [:]
            )
            wasFullFetch = true
        }

        Self.logger.info(
            """
            News aggregation done: orgId=\(orgId, privacy: .private(mask: .hash)) \
            totalCount=\(result.announcements.count, privacy: .public) failed=\(result.failed, privacy: .public) \
            full=\(wasFullFetch, privacy: .public)
            """
        )

        await self.store(
            result, orgId: orgId, prior: prior, startedAt: runStartedAt, wasFullFetch: wasFullFetch, epoch: epoch
        )
    }

    /// Writes an aggregation result. A complete full fetch replaces the
    /// org's rows; anything else only upserts. The delta watermark advances
    /// only when every branch succeeded.
    private func store(
        _ result: BranchResult,
        orgId: String,
        prior: SyncOperation?,
        startedAt: Date,
        wasFullFetch: Bool,
        epoch: SessionEpoch.Token
    ) async {
        do {
            // Signed out while the pull ran: these rows belong to the
            // previous account and must not outlive the wipe.
            try self.sessionEpoch.check(epoch)
            if FullSyncPolicy.mayReconcile(wasFullFetch: wasFullFetch, anyBranchFailed: result.failed) {
                try await self.repository.reconcileAll(result.announcements, orgId: orgId)
            } else {
                try await self.repository.upsertAll(result.announcements)
            }
        } catch {
            Self.logger.error(
                """
                News aggregation store failed: orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return
        }
        guard result.failed == false else {
            Self.logger.notice(
                "News aggregation: branch failure(s) – delta watermark NOT advanced: orgId=\(orgId, privacy: .private(mask: .hash))"
            )
            return
        }
        guard self.sessionEpoch.isCurrent(epoch) else { return }
        try? await self.syncOperationRepository?.upsert(FullSyncPolicy.completedOperation(
            prior: prior, orgId: orgId, resource: .news, startedAt: startedAt, wasFullFetch: wasFullFetch
        ))
        guard self.sessionEpoch.isCurrent(epoch) else { return }
        self.lastSuccessfulSyncAt[orgId] = startedAt
    }

    private func aggregateBranches(
        client: JsonApiClient,
        userId: String,
        orgId: String,
        filters: [String: String]
    ) async -> BranchResult {
        let userNews = await self.pullAnnouncements(
            from: "users/\(userId)/news",
            seminarId: nil,
            client: client,
            orgId: orgId,
            filters: filters
        )
        // The user feed runs first and alone: a server that refuses the delta
        // filter refuses it on every news route, so this one request answers
        // for all of them instead of one per course.
        if filters.isNotEmpty,
           await SyncCapabilityStore.shared.isUpdatedSinceRejected(orgId: orgId, resource: .news) {
            return userNews
        }
        // System-wide announcements (`GET /studip/news`) – the notices on
        // the Stud.IP start page shown to every user regardless of course
        // enrolment. Without this branch, institution-wide announcements
        // never reached the app even though personal + course news did.
        // Tolerates 404/403 so an install that does not expose the route
        // degrades gracefully instead of failing the whole aggregation.
        async let globalNews = self.pullAnnouncements(
            from: "studip/news",
            seminarId: nil,
            client: client,
            orgId: orgId,
            filters: filters,
            toleratesAbsence: true
        )
        async let courseNews = self.pullCourseAnnouncements(
            userId: userId,
            client: client,
            orgId: orgId,
            filters: filters
        )
        let u = userNews
        let g = await globalNews
        let c = await courseNews
        // A news item published in several courses arrives once per course
        // (and again through the user feed); stored one by one, the last
        // write would decide its course. Merged, it keeps all of them.
        return BranchResult(
            announcements: Announcement.mergingAssignments(u.announcements + g.announcements + c.announcements),
            failed: u.failed || g.failed || c.failed
        )
    }

    // MARK: - Delta-sync helpers

    /// Reads the previous sync record. `nil` either means "never synced
    /// before" or "no sync-operation repository wired" – both fetch fully.
    private func priorOperation(orgId: String) async -> SyncOperation? {
        try? await self.syncOperationRepository?.find(orgId: orgId, resource: .news)
    }

    /// Course-scoped news for the per-course detail view. Single
    /// pagination, errors propagate so the caller renders an error
    /// state.
    public func syncSingleCourse(seminarId: String, orgId: String) async throws {
        let epoch = self.sessionEpoch.current
        let client = try await clientProvider(orgId)
        let path = "courses/\(seminarId)/news"
        Self.logger.info(
            "News sync (single) starting: orgId=\(orgId, privacy: .private(mask: .hash)) path=\(path, privacy: .private(mask: .hash))"
        )

        var resources: [AnnouncementResource] = []
        do {
            for resource in try await client.collectPages(AnnouncementResource.self, at: path) {
                resources.append(resource)
            }
        } catch {
            Self.logger.error(
                """
                News sync (single) failed: path=\(path, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            throw error
        }

        Self.logger.info(
            """
            News sync (single) returned: path=\(path, privacy: .private(mask: .hash)) \
            count=\(resources.count, privacy: .public)
            """
        )

        let domain = resources.map {
            Announcement.from(resource: $0, orgId: orgId, seminarId: seminarId)
        }
        try self.sessionEpoch.check(epoch)
        try await self.repository.upsertAll(domain)
    }

    // MARK: - Aggregation helpers

    /// Result of one aggregation branch: the announcements plus whether *any*
    /// part of the branch failed. A failed branch means the delta watermark must
    /// stay put (else changes during the failed window are lost permanently).
    private struct BranchResult {
        var announcements: [Announcement]
        var failed: Bool
    }

    /// Pulls one news branch (a `…/news` collection) and maps it to
    /// domain announcements.
    ///
    /// - Parameter toleratesAbsence: when `true`, an HTTP 404 / 403 is
    ///   treated as "this server does not expose the route" – the branch
    ///   returns empty **without** flagging a failure, so a missing global
    ///   feed never blocks the delta watermark. Used for the optional
    ///   `studip/news` global branch, which not every Stud.IP install /
    ///   permission level serves, and for the courses: one that refuses
    ///   its news would refuse them on every run.
    private func pullAnnouncements(
        from path: String,
        seminarId: String?,
        client: JsonApiClient,
        orgId: String,
        filters: [String: String] = [:],
        toleratesAbsence: Bool = false
    ) async -> BranchResult {
        do {
            var resources: [AnnouncementResource] = []
            for resource in try await client.collectPages(AnnouncementResource.self, at: path, filters: filters) {
                resources.append(resource)
            }
            // Log the newest item's creation date so a stale-feed report can be
            // diagnosed straight from the logs: does the server actually return
            // current news for this branch, or only old ones? Dates are not PII.
            let newest = resources.map(\.mkdate).max().map { DeltaSyncFilter.iso8601.string(from: $0) } ?? "none"
            Self.logger.info(
                """
                News aggregation branch: path=\(path, privacy: .private(mask: .hash)) \
                count=\(resources.count, privacy: .public) newest=\(newest, privacy: .public) \
                delta=\(!filters.isEmpty, privacy: .public)
                """
            )
            return BranchResult(
                announcements: resources.map { Announcement.from(resource: $0, orgId: orgId, seminarId: seminarId) },
                failed: false
            )
        } catch {
            if DeltaSyncFilter.isUpdatedSinceRejection(error) {
                await SyncCapabilityStore.shared.markUpdatedSinceRejected(
                    orgId: orgId, resource: .news
                )
            }
            if toleratesAbsence, let apiError = error as? JsonApiError,
               apiError.status == 404 || apiError.status == 403 {
                Self.logger.notice(
                    """
                    News aggregation branch absent (tolerated): path=\(path, privacy: .private(mask: .hash)) \
                    status=\(apiError.status, privacy: .public)
                    """
                )
                return BranchResult(announcements: [], failed: false)
            }
            Self.logger.error(
                """
                News aggregation branch failed: path=\(path, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return BranchResult(announcements: [], failed: true)
        }
    }

    /// Fetches the user's courses, then pulls news for each course in
    /// parallel (capped at `aggregationConcurrency` – gentle on
    /// Stud.IP's connection limit).
    private func pullCourseAnnouncements(
        userId: String,
        client: JsonApiClient,
        orgId: String,
        filters: [String: String] = [:]
    ) async -> BranchResult {
        let courseIds: [String]
        do {
            var ids: [String] = []
            for course in try await client.collectPages(CourseResource.self, at: "users/\(userId)/courses") {
                ids.append(course.id)
            }
            courseIds = ids
            Self.logger.info(
                """
                News aggregation course list: orgId=\(orgId, privacy: .private(mask: .hash)) \
                courseCount=\(courseIds.count, privacy: .public)
                """
            )
        } catch {
            Self.logger.error(
                """
                News aggregation course list failed: orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return BranchResult(announcements: [], failed: true)
        }

        return await withTaskGroup(of: BranchResult.self) { group in
            var iterator = courseIds.makeIterator()
            let maxInflight = Self.aggregationConcurrency

            func enqueueNext() {
                guard let courseId = iterator.next() else { return }
                group.addTask { [self] in
                    await self.pullAnnouncements(
                        from: "courses/\(courseId)/news",
                        seminarId: courseId,
                        client: client,
                        orgId: orgId,
                        filters: filters,
                        toleratesAbsence: true
                    )
                }
            }

            for _ in 0 ..< min(maxInflight, courseIds.count) {
                enqueueNext()
            }

            var collected: [Announcement] = []
            var anyFailed = false
            while let batch = await group.next() {
                collected.append(contentsOf: batch.announcements)
                anyFailed = anyFailed || batch.failed
                enqueueNext()
            }
            return BranchResult(announcements: collected, failed: anyFailed)
        }
    }
}

// MARK: - Session

public extension AnnouncementSyncService {
    /// Cancels every in-flight run and forgets the cooldown stamps. A logout
    /// step that runs after the session epoch advanced and before the tenant
    /// wipe: awaiting the cancelled runs means none of them can still write
    /// once the store is empty, and a re-login within the cooldown pulls
    /// fresh instead of being skipped.
    func reset() async {
        let running = Array(self.inFlightSyncTasks.values) + Array(self.inFlightUserFeedTasks.values)
        self.inFlightSyncTasks.removeAll()
        self.inFlightUserFeedTasks.removeAll()
        self.lastSuccessfulSyncAt.removeAll()
        self.lastUserFeedSuccessAt.removeAll()
        for task in running {
            task.cancel()
        }
        for task in running {
            await task.value
        }
        self.lastSuccessfulSyncAt.removeAll()
        self.lastUserFeedSuccessAt.removeAll()
    }
}
