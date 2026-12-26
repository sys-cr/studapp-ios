//
//  EventSyncService.swift
//  StudIpCore / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Shared sync path for every call site that fetches events from the
//  server. A single source (`users/{id}/events`) misses course events,
//  so this service reads both.
//
//  Structure mirrors ``AnnouncementSyncService``:
//    - `syncAggregated(orgId:)` pulls `users/{me}/events` plus
//      `courses/{id}/events` for every enrolled course, in parallel
//      (task group, concurrency 6). Per-branch failures are logged, not
//      thrown: one forbidden course must not sink the whole aggregation.
//      The repository deduplicates on `(id, orgId)`; an event present in
//      both feeds is identical, so last write wins without data loss.
//    - `syncSingleCourse(courseId:orgId:)` pulls one course and throws,
//      so the caller can render an error state.
//    - Where the discovery announces `userEvents`, the aggregation and the
//      user-feed pull read the app-connect calendar route instead
//      (``UserEventsCapability``): one route with personal entries, the
//      dates of the courses the person shows in the calendar and their
//      colour groups, in two-week windows. A route that answers 404, or
//      401 after the token refresh, sends that run down the core path.
//
//  Takes a client-provider closure like ``FileRefSyncService``, so
//  StudIpCore stays independent of StudIpPlatform.
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// Fetches personal and per-course events and upserts them into the local cache.
public actor EventSyncService {
    // MARK: - Dependencies

    private let clientProvider: @Sendable (String) async throws -> JsonApiClient
    private let repository: any EventRepository
    /// Optional delta-sync tracker – same opt-in pattern as
    /// ``AnnouncementSyncService``. When supplied, `syncAggregated`
    /// reads the previous `lastSuccessAt` stamp and passes it as
    /// `?filter[updated_since]=…` so Stud.IP only returns deltas.
    private let syncOperationRepository: (any SyncOperationRepository)?
    private let now: @Sendable () -> Date
    /// Session generation; a run started before a logout persists nothing.
    private let sessionEpoch: SessionEpoch
    /// Whether the institution's discovery announced the app-connect
    /// calendar route (``UserEventsCapability``).
    private let userEventsEnabled: @Sendable (_ orgId: String) async -> Bool
    /// Receives the person's colour group per course id from the calendar
    /// route. The receiver decides whether a colour the person chose in the
    /// app keeps precedence; nothing is written back to Stud.IP.
    private let onCourseColorGroups: (@Sendable (_ groups: [String: Int], _ orgId: String) async -> Void)?

    /// In-flight sync tasks, keyed by orgId. Lets multiple concurrent
    /// callers (HomeCover, MainTab bootstrap, EventsView pull-to-
    /// refresh) join a single sync run instead of triggering parallel
    /// network round-trips. Actor isolation makes the check-and-set
    /// atomic – see the early-return guard in `syncAggregated`.
    private var inFlightSyncTasks: [String: Task<Void, Never>] = [:]

    /// Separate in-flight tracker for ``syncUserFeedOnly``. Kept apart
    /// from ``inFlightSyncTasks`` because the user-feed pull and the
    /// full aggregation have different result scopes – a caller asking
    /// for the full aggregation must not join an in-flight user-feed
    /// run and silently miss the per-course branches.
    private var inFlightUserFeedTasks: [String: Task<Void, Never>] = [:]

    /// Timestamp of the last successful ``syncUserFeedOnly`` per orgId.
    /// Used by a short cooldown gate (``userFeedCooldownSeconds``) that
    /// collapses near-simultaneous double-fires: on cold start two
    /// `userOnly` runs can arrive ~220 ms apart (MainTab
    /// fanout + HomeCoverViewModel.loadUpcomingEvents) because the
    /// first run already finished before the second one started, so
    /// ``inFlightUserFeedTasks`` couldn't dedup. 5 s is short enough
    /// that a legitimate later trigger (scenePhase wake, tab switch
    /// 30 s later) still runs, long enough to swallow the double-fire.
    private var lastUserFeedSuccessAt: [String: Date] = [:]
    private static let userFeedCooldownSeconds: TimeInterval = 5

    /// Timestamp of the last successful sync per orgId. Used by the
    /// cooldown gate to skip repeat triggers that arrive within
    /// `cooldownSeconds` of the last good run – e.g. quick tab-switches
    /// that fire `.onAppear` repeatedly. Pull-to-refresh bypasses the
    /// gate via `force: true`.
    ///
    /// **Only `syncAggregated` reads / writes this**: ``syncUserFeedOnly``
    /// is cheap (one HTTP request) and a successful user-feed run must
    /// not cooldown-skip the full aggregation that runs when the user
    /// then opens the events tab.
    private var lastSuccessfulSyncAt: [String: Date] = [:]

    /// Orgs whose running aggregation has stored a result in which every
    /// request got an answer. Emptied into ``failedRuns`` when the run ends.
    private var answeredRuns: Set<String> = []

    /// Orgs whose last aggregation left it open whether there are events:
    /// the server was not reached, a request failed or the store did.
    private var failedRuns: Set<String> = []

    /// How long after a successful sync any non-forced caller is
    /// short-circuited with cached data. Long enough that tab-switch
    /// bursts collapse, short enough that a user opening the tab
    /// "later" still gets a fresh pull.
    private static let cooldownSeconds: TimeInterval = 60

    /// Max parallel per-course pulls during aggregation, same as
    /// ``AnnouncementSyncService``: a balance between throughput and load
    /// on the institution's server.
    private static let aggregationConcurrency = 6

    /// Windows of the calendar route the full aggregation reads, around the
    /// start of today. The app shows the calendar in the events list (every
    /// upcoming date, recent ones behind "show past"), on the home cover
    /// (14 days ahead), in the widget (7 days) and in the session reminders
    /// (14 days plus the lead time). One window back keeps two weeks of the
    /// past; thirteen ahead reach 26 weeks, a whole semester of course dates
    /// as the per-course feeds deliver them. The user-feed pull reads only
    /// the window starting today, enough for the home cover and the widget.
    static let userEventsPastWindows = 1
    static let userEventsFutureWindows = 13

    /// Step between two window starts: one window less an hour. The server
    /// counts its two weeks in its own time zone, so across a daylight-saving
    /// change a window can end an hour early; the overlap leaves no gap, and
    /// an entry that comes with both windows is kept once by its id.
    static let userEventsWindowStep = UserEventsCapability.windowLength - 3_600

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "core.sync.events"
    )

    // MARK: - Init

    /// Creates the service; pass a sync-operation repository to enable delta sync.
    public init(
        clientProvider: @Sendable @escaping (String) async throws -> JsonApiClient,
        repository: any EventRepository,
        syncOperationRepository: (any SyncOperationRepository)? = nil,
        now: @Sendable @escaping () -> Date = { Date() },
        sessionEpoch: SessionEpoch = .shared,
        userEventsEnabled: @Sendable @escaping (_ orgId: String) async -> Bool = { _ in false },
        onCourseColorGroups: (@Sendable (_ groups: [String: Int], _ orgId: String) async -> Void)? = nil
    ) {
        self.clientProvider = clientProvider
        self.repository = repository
        self.syncOperationRepository = syncOperationRepository
        self.now = now
        self.sessionEpoch = sessionEpoch
        self.userEventsEnabled = userEventsEnabled
        self.onCourseColorGroups = onCourseColorGroups
    }

    // MARK: - Public sync entry points

    /// Aggregates events from the personal feed (`users/{me}/events`) and
    /// every enrolled course's feed (`courses/{id}/events`). Best effort:
    /// branch failures are logged, not thrown. Safe to call repeatedly;
    /// `repository.upsertAll` is last-write-wins. At least daily (see
    /// ``FullSyncPolicy``) it fetches everything and, when every branch
    /// succeeded, removes events deleted on the server.
    public func syncAggregated(orgId: String, force: Bool = false) async {
        // Cooldown: if a successful sync ran in the last
        // `cooldownSeconds` and the caller did not force a refresh,
        // short-circuit. Pull-to-refresh passes `force: true`; all
        // ambient triggers (bootstrap, tab `.onAppear`, scenePhase)
        // pass `force: false`.
        if !force,
           FullSyncPolicy.isCoolingDown(
               since: self.lastSuccessfulSyncAt[orgId], now: self.now(), seconds: Self.cooldownSeconds
           ) {
            BootTimeline.shared.event(
                BootPhase.syncEvent, info: "cooldown-skip"
            )
            return
        }
        // Dedup: if a sync for this org is already running, join it
        // instead of starting a second one. The check + set runs
        // synchronously inside the actor (no awaits) so multiple
        // concurrent callers race deterministically: exactly one
        // wins the slot, all others join.
        if let existing = self.inFlightSyncTasks[orgId] {
            BootTimeline.shared.event(
                BootPhase.syncEvent, info: "joined-in-flight"
            )
            await existing.value
            return
        }
        // Captured at the call: a logout before the task starts still counts.
        let epoch = self.sessionEpoch.current
        let task = Task<Void, Never> { [self] in
            self.answeredRuns.remove(orgId)
            await self.runAggregatedSync(orgId: orgId, epoch: epoch)
            if self.answeredRuns.remove(orgId) == nil {
                self.failedRuns.insert(orgId)
            } else {
                self.failedRuns.remove(orgId)
            }
        }
        self.inFlightSyncTasks[orgId] = task
        await task.value
        if self.inFlightSyncTasks[orgId] == task {
            self.inFlightSyncTasks[orgId] = nil
        }
    }

    /// Cold-start-friendly entry point that pulls **only**
    /// `users/{me}/events`. Skips the per-course fan-out (one request
    /// per course) so the home cover's "Heute"-Widget can populate
    /// without the full sync.event cascade. On cold start, `sync.event`
    /// is dominated by per-course pulls, while the home widget shows
    /// only today's few events.
    ///
    /// Does **not** participate in `syncAggregated`'s cooldown so
    /// a follow-up events-tab open still triggers the full sync.
    /// Has its own in-flight dedup keyed by orgId.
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
                BootPhase.syncEvent, info: "userOnly cooldown-skip"
            )
            return
        }
        if let existing = self.inFlightUserFeedTasks[orgId] {
            BootTimeline.shared.event(
                BootPhase.syncEvent, info: "userOnly joined-in-flight"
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

    private func runAggregatedSync(orgId: String, epoch: SessionEpoch.Token) async {
        let timelineToken = BootTimeline.shared.beginInterval(BootPhase.syncEvent)
        defer { BootTimeline.shared.endInterval(timelineToken) }

        // Capture stamp before the network call (see
        // ``AnnouncementSyncService.syncAggregated`` for the same
        // pattern + rationale).
        let runStartedAt = self.now()
        let prior = await self.priorOperation(orgId: orgId)
        let deltaRejected = await SyncCapabilityStore.shared.isUpdatedSinceRejected(orgId: orgId, resource: .events)
        let filters = DeltaSyncFilter.filters(forStamp: FullSyncPolicy.deltaStamp(
            prior: prior, now: runStartedAt, deltaRejected: deltaRejected
        ))

        let client: JsonApiClient
        do {
            client = try await self.clientProvider(orgId)
        } catch {
            Self.logger.error(
                """
                Event aggregation failed (client): orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return
        }

        if await self.syncFromUserEvents(client: client, orgId: orgId, startedAt: runStartedAt, epoch: epoch) {
            return
        }

        let userId: String
        do {
            userId = try await client.currentUserId()
        } catch {
            Self.logger.error(
                """
                Event aggregation failed (userId): orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return
        }

        var result = await self.aggregateBranches(
            client: client, userId: userId, orgId: orgId, filters: filters
        )
        var wasFullFetch = filters.isEmpty

        // If the first branch hit a delta-sync rejection, drop the
        // filter and retry once. The capability flag is now set, so
        // the retry takes the no-filter path on its own.
        let rejected = await SyncCapabilityStore.shared.isUpdatedSinceRejected(
            orgId: orgId, resource: .events
        )
        if rejected, !filters.isEmpty {
            Self.logger.notice(
                "Event aggregation retry without updated_since: orgId=\(orgId, privacy: .private(mask: .hash))"
            )
            result = await self.aggregateBranches(
                client: client, userId: userId, orgId: orgId, filters: [:]
            )
            wasFullFetch = true
        }

        Self.logger.info(
            """
            Event aggregation done: orgId=\(orgId, privacy: .private(mask: .hash)) \
            totalCount=\(result.events.count, privacy: .public) failed=\(result.failed, privacy: .public) \
            full=\(wasFullFetch, privacy: .public)
            """
        )

        await self.store(
            result, orgId: orgId, prior: prior, startedAt: runStartedAt, wasFullFetch: wasFullFetch, epoch: epoch
        )
    }

    /// Writes an aggregation result. A complete full fetch replaces the
    /// org's rows; anything else only upserts. The delta watermark advances
    /// only when every branch succeeded – a partial failure must re-request
    /// its window next time, otherwise changes in it are lost permanently.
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
                try await self.repository.reconcileAll(result.events, orgId: orgId)
            } else {
                try await self.repository.upsertAll(result.events)
            }
        } catch {
            Self.logger.error(
                """
                Event aggregation store failed: orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return
        }
        if result.unanswered == false { self.answeredRuns.insert(orgId) }
        guard result.failed == false else {
            Self.logger.notice(
                "Event aggregation: branch failure(s) – delta watermark NOT advanced: orgId=\(orgId, privacy: .private(mask: .hash))"
            )
            return
        }
        guard self.sessionEpoch.isCurrent(epoch) else { return }
        try? await self.syncOperationRepository?.upsert(FullSyncPolicy.completedOperation(
            prior: prior, orgId: orgId, resource: .events, startedAt: startedAt, wasFullFetch: wasFullFetch
        ))
        guard self.sessionEpoch.isCurrent(epoch) else { return }
        self.lastSuccessfulSyncAt[orgId] = startedAt
    }

    /// Result of one aggregation branch: the events plus whether *any* part of
    /// the branch failed. A failed branch means the delta watermark must stay put.
    struct BranchResult {
        var events: [Event]
        var failed: Bool
        /// A request of the branch got no usable answer. A 403 or 404 is
        /// one: the person sees no events there, now or on a retry.
        var unanswered = false
    }

    private func aggregateBranches(
        client: JsonApiClient,
        userId: String,
        orgId: String,
        filters: [String: String]
    ) async -> BranchResult {
        async let personal = self.pullEvents(
            from: "users/\(userId)/events",
            courseId: nil,
            client: client,
            orgId: orgId,
            filters: filters
        )
        async let courses = self.pullCourseEvents(
            userId: userId,
            client: client,
            orgId: orgId,
            filters: filters
        )
        let p = await personal
        let c = await courses
        return BranchResult(
            events: p.events + c.events,
            failed: p.failed || c.failed,
            unanswered: p.unanswered || c.unanswered
        )
    }

    // MARK: - Delta-sync helpers

    private func priorOperation(orgId: String) async -> SyncOperation? {
        try? await self.syncOperationRepository?.find(orgId: orgId, resource: .events)
    }

    /// Course-scoped sync for the course detail's upcoming events. Throws
    /// on failure.
    public func syncSingleCourse(courseId: String, orgId: String) async throws {
        let epoch = self.sessionEpoch.current
        let client = try await clientProvider(orgId)
        let path = "courses/\(courseId)/events"
        Self.logger.info(
            """
            Event sync (single) starting: orgId=\(orgId, privacy: .private(mask: .hash)) \
            path=\(path, privacy: .private(mask: .hash))
            """
        )

        var resources: [EventResource] = []
        do {
            for resource in try await client.collectPages(EventResource.self, at: path) {
                resources.append(resource)
            }
        } catch {
            Self.logger.error(
                """
                Event sync (single) failed: path=\(path, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            throw error
        }

        Self.logger.info(
            """
            Event sync (single) returned: path=\(path, privacy: .private(mask: .hash)) \
            count=\(resources.count, privacy: .public)
            """
        )

        let domain = resources.map {
            Event.from(resource: $0, orgId: orgId, courseId: courseId)
        }
        try self.sessionEpoch.check(epoch)
        try await self.repository.upsertAll(domain)
    }

    // MARK: - Aggregation helpers

    /// Pulls events from one path. Always returns a result; failures are
    /// logged so one failing course does not break the aggregation.
    private func pullEvents(
        from path: String,
        courseId: String?,
        client: JsonApiClient,
        orgId: String,
        filters: [String: String] = [:]
    ) async -> BranchResult {
        do {
            var resources: [EventResource] = []
            for resource in try await client.collectPages(EventResource.self, at: path, filters: filters) {
                resources.append(resource)
            }
            Self.logger.info(
                """
                Event aggregation branch: path=\(path, privacy: .private(mask: .hash)) \
                count=\(resources.count, privacy: .public)
                """
            )
            return BranchResult(
                events: resources.map { Event.from(resource: $0, orgId: orgId, courseId: courseId) },
                failed: false
            )
        } catch {
            if DeltaSyncFilter.isUpdatedSinceRejection(error) {
                await SyncCapabilityStore.shared.markUpdatedSinceRejected(
                    orgId: orgId, resource: .events
                )
            }
            Self.logger.error(
                """
                Event aggregation branch failed: path=\(path, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            // failed=true → the caller must NOT advance the delta watermark, or
            // changes from this failed window would be silently dropped forever.
            // A course that refuses its dates would refuse them on every run,
            // so that answer counts as "no dates" and holds nothing up.
            let status = (error as? JsonApiError)?.status
            let isRefusal = status == 403 || status == 404
            return BranchResult(
                events: [], failed: isRefusal == false || courseId == nil, unanswered: isRefusal == false
            )
        }
    }

    /// Loads the user's courses and pulls each course's events in
    /// parallel, capped at `aggregationConcurrency` to respect the
    /// server's connection limit.
    private func pullCourseEvents(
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
                Event aggregation course list: orgId=\(orgId, privacy: .private(mask: .hash)) \
                courseCount=\(courseIds.count, privacy: .public)
                """
            )
        } catch {
            Self.logger.error(
                """
                Event aggregation course list failed: orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return BranchResult(events: [], failed: true, unanswered: true)
        }

        return await withTaskGroup(of: BranchResult.self) { group in
            var iterator = courseIds.makeIterator()
            let maxInflight = Self.aggregationConcurrency

            func enqueueNext() {
                guard let courseId = iterator.next() else { return }
                group.addTask { [self] in
                    await self.pullEvents(
                        from: "courses/\(courseId)/events",
                        courseId: courseId,
                        client: client,
                        orgId: orgId,
                        filters: filters
                    )
                }
            }

            for _ in 0 ..< min(maxInflight, courseIds.count) {
                enqueueNext()
            }

            var collected: [Event] = []
            var anyFailed = false
            var anyUnanswered = false
            while let batch = await group.next() {
                collected.append(contentsOf: batch.events)
                anyFailed = anyFailed || batch.failed
                anyUnanswered = anyUnanswered || batch.unanswered
                enqueueNext()
            }
            return BranchResult(events: collected, failed: anyFailed, unanswered: anyUnanswered)
        }
    }
}

// MARK: - User feed

extension EventSyncService {
    private func runUserFeedOnlySync(orgId: String, epoch: SessionEpoch.Token) async {
        let timelineToken = BootTimeline.shared.beginInterval(
            BootPhase.syncEvent, info: "userOnly"
        )
        defer { BootTimeline.shared.endInterval(timelineToken) }

        let client: JsonApiClient
        do {
            client = try await self.clientProvider(orgId)
        } catch {
            Self.logger.error(
                """
                Event user-feed failed (client): orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return
        }
        let collected: [Event]
        if await self.userEventsEnabled(orgId),
           case let .pulled(result, colorGroups) = await self.pullUserEvents(
               client: client,
               orgId: orgId,
               windowStarts: self.userEventsWindowStarts(past: 0, future: 1)
           ) {
            collected = result.events
            await self.deliverColorGroups(colorGroups, orgId: orgId, epoch: epoch)
        } else {
            let userId: String
            do {
                userId = try await client.currentUserId()
            } catch {
                Self.logger.error(
                    """
                    Event user-feed failed (userId): orgId=\(orgId, privacy: .private(mask: .hash)) \
                    error=\(String(describing: error), privacy: .private(mask: .hash))
                    """
                )
                return
            }
            // No delta filter – user feed is small and the delta state
            // belongs to the full aggregation. Mixing would poison the
            // sync-operation stamp.
            collected = await self.pullEvents(
                from: "users/\(userId)/events",
                courseId: nil,
                client: client,
                orgId: orgId,
                filters: [:]
            ).events
        }
        Self.logger.info(
            "Event user-feed done: orgId=\(orgId, privacy: .private(mask: .hash)) count=\(collected.count, privacy: .public)"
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
                Event user-feed upsert failed: orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
        }
    }
}

// MARK: - App-connect calendar route

extension EventSyncService {
    /// What reading the calendar route came to.
    enum UserEventsOutcome {
        /// The windows were read; `failed` when one of them failed, so the
        /// result may be incomplete.
        case pulled(BranchResult, colorGroups: [String: Int])
        /// The route is not there for this run (404, or 401 after the token
        /// refresh); the caller takes the core path.
        case routeUnavailable
    }

    /// One window's answer.
    private enum WindowOutcome {
        case events([EventResource])
        case failed
        case routeUnavailable
    }

    /// Starts of the calendar-route windows: `past` windows before the start
    /// of today and `future` windows from it, ``userEventsWindowStep`` apart.
    func userEventsWindowStarts(past: Int, future: Int, calendar: Calendar = .current) -> [Date] {
        Self.userEventsWindowStarts(now: self.now(), past: past, future: future, calendar: calendar)
    }

    static func userEventsWindowStarts(now: Date, past: Int, future: Int, calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (-past ..< future).map { today.addingTimeInterval(TimeInterval($0) * Self.userEventsWindowStep) }
    }

    /// Reads every window, `aggregationConcurrency` at a time. Entries are
    /// keyed by id, so one that comes with two windows is kept once. A
    /// personal `calendar-events` entry belongs to no course.
    func pullUserEvents(client: JsonApiClient, orgId: String, windowStarts: [Date]) async -> UserEventsOutcome {
        let outcomes = await withTaskGroup(of: WindowOutcome.self) { group in
            var iterator = windowStarts.makeIterator()
            func enqueueNext() {
                guard let start = iterator.next() else { return }
                group.addTask {
                    await Self.pullUserEventsWindow(start: start, client: client, orgId: orgId)
                }
            }
            for _ in 0 ..< min(Self.aggregationConcurrency, windowStarts.count) {
                enqueueNext()
            }
            var collected: [WindowOutcome] = []
            while let outcome = await group.next() {
                collected.append(outcome)
                if case .routeUnavailable = outcome {
                    group.cancelAll()
                    continue
                }
                enqueueNext()
            }
            return collected
        }

        if outcomes.contains(where: { if case .routeUnavailable = $0 { true } else { false } }) {
            return .routeUnavailable
        }
        var resources: [EventResource] = []
        var failed = false
        for outcome in outcomes {
            if case let .events(items) = outcome { resources.append(contentsOf: items) } else { failed = true }
        }
        let (events, colorGroups) = Self.merge(resources, orgId: orgId)
        Self.logger.info(
            """
            Event calendar route: orgId=\(orgId, privacy: .private(mask: .hash)) \
            count=\(events.count, privacy: .public) failed=\(failed, privacy: .public)
            """
        )
        let sorted = events.values.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
        return .pulled(BranchResult(events: sorted, failed: failed), colorGroups: colorGroups)
    }

    /// Entries keyed by id, so one that comes with two windows is kept once,
    /// and the colour group of every course a course date names.
    private static func merge(_ resources: [EventResource], orgId: String) -> ([String: Event], [String: Int]) {
        var events: [String: Event] = [:]
        var colorGroups: [String: Int] = [:]
        for resource in resources {
            events[resource.id] = Event.from(resource: resource, orgId: orgId)
            if let courseId = resource.courseId, let group = resource.colorGroup {
                colorGroups[courseId] = group
            }
        }
        return (events, colorGroups)
    }

    private static func pullUserEventsWindow(start: Date, client: JsonApiClient, orgId: String) async -> WindowOutcome {
        do {
            return try await .events(RateLimitRetry.standard.run {
                try await client.userEvents(windowStart: start)
            })
        } catch let error as JsonApiError where error.isAppConnectRouteSwitchedOff || error.status == 401 {
            Self.logger.notice(
                """
                Event calendar route gone, core path for this run: orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return .routeUnavailable
        } catch {
            Self.logger.error(
                """
                Event calendar route window failed: orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return .failed
        }
    }

    /// Reads the full horizon from the calendar route and stores it. `false`
    /// when the feature is not announced or the route is gone for this
    /// run – the caller takes the core path then.
    func syncFromUserEvents(
        client: JsonApiClient,
        orgId: String,
        startedAt: Date,
        epoch: SessionEpoch.Token
    ) async -> Bool {
        guard await self.userEventsEnabled(orgId) else { return false }
        let starts = self.userEventsWindowStarts(past: Self.userEventsPastWindows, future: Self.userEventsFutureWindows)
        guard case let .pulled(result, colorGroups) = await self.pullUserEvents(
            client: client, orgId: orgId, windowStarts: starts
        ) else { return false }
        await self.storeUserEvents(result, orgId: orgId, startedAt: startedAt, epoch: epoch)
        await self.deliverColorGroups(colorGroups, orgId: orgId, epoch: epoch)
        return true
    }

    /// Writes the calendar route's result. Every window answered: the route
    /// gave the whole calendar for the covered span, so the org's other rows
    /// go. A window failed: upsert only. The delta watermark of the core
    /// path stays untouched – the route has no delta filter.
    private func storeUserEvents(
        _ result: BranchResult,
        orgId: String,
        startedAt: Date,
        epoch: SessionEpoch.Token
    ) async {
        do {
            try self.sessionEpoch.check(epoch)
            if result.failed {
                try await self.repository.upsertAll(result.events)
            } else {
                try await self.repository.reconcileAll(result.events, orgId: orgId)
            }
        } catch {
            Self.logger.error(
                """
                Event calendar route store failed: orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return
        }
        guard result.failed == false, self.sessionEpoch.isCurrent(epoch) else { return }
        self.answeredRuns.insert(orgId)
        self.lastSuccessfulSyncAt[orgId] = startedAt
    }

    private func deliverColorGroups(_ groups: [String: Int], orgId: String, epoch: SessionEpoch.Token) async {
        guard groups.isEmpty == false, let onCourseColorGroups, self.sessionEpoch.isCurrent(epoch) else { return }
        await onCourseColorGroups(groups, orgId)
    }
}

// MARK: - Freshness

public extension EventSyncService {
    /// Start of the last aggregation for `orgId` in which every branch
    /// succeeded; `nil` before the first one in this process or after
    /// ``reset()``.
    func lastSuccessfulSync(orgId: String) -> Date? {
        self.lastSuccessfulSyncAt[orgId]
    }

    /// Whether the last ``syncAggregated(orgId:force:)`` for `orgId` left it
    /// open if there are events, so an empty cache does not mean "none".
    /// Courses that refuse their events (403, 404) do not count as a failure.
    func lastRunFailed(orgId: String) -> Bool {
        self.failedRuns.contains(orgId)
    }
}

// MARK: - Session

public extension EventSyncService {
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
        self.failedRuns.removeAll()
    }
}
