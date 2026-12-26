// FileRefSyncService.swift
// StudIpCore / Sync
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Background-sync service. Platform-neutral service that extracts the
// existing "pull all folders + all FileRefs per course" path out of
// ``AllFilesByCourseViewModel`` and adds a diff computation against the
// local cache.
// Responsibilities:
// - `syncSemester(orgId:semesterId:)` – pulls folders + FileRefs in
// parallel for every course of the semester and returns a diff.
// - `syncCourse(orgId:courseId:)` – pulls for a single course and
// returns a diff. It is the unit of parallelism in `syncSemester`.
// - `markFirstRunDoneIfNeeded(orgId:)` – maintains the
// ``SyncResource/fileRefs`` entry in the ``SyncOperationRepository``
// so callers (the notification dispatcher) know whether the run
// was the "first" of the app's lifetime per org.
// Architecture: closure-wrap pattern like ``ScheduleSyncService`` and
// ``FileUploadService`` – the service only knows ``JsonApiClient`` from
// ``StudIpCore``, not the ``JsonApiClientFactory`` from ``StudIpPlatform``.
// Delta-sync caveat: FileRef pulls deliberately do **not** pass
// `?filter[updated_since]` – a partial fetch would only return changed
// FileRefs, and the subsequent ``FileRefRepository.pruneFolder`` would
// treat every untouched (= unchanged) bestand as deleted on the server.
// Until Stud.IP exposes a tombstone / deletion-feed route, FileRef
// remains on full-folder pulls. The sync stamp in
// ``SyncOperationRepository`` is still maintained so the next "first
// run" check and the home-cover freshness UX have something to read.

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(OSLog)
    import OSLog
#endif

/// Shared sync path for **all** call sites that want to fetch FileRefs
/// from the server – `AllFilesByCourseViewModel`, `HomeCoverViewModel`,
/// and the background sync (`StudIpPlatform/BackgroundSync`).
/// **Idempotent**: parallel calls for the same `orgId` are safe because
/// pulls run at folder / FileRef granularity and the repository makes
/// `upsertAll` + `pruneFolder` atomic (last-write-wins; FileRefs are
/// server authority).
public actor FileRefSyncService {
    // MARK: - Dependencies

    private let clientProvider: @Sendable (String) async throws -> JsonApiClient
    private let courseRepository: any CourseRepository
    private let folderRepository: any FolderRepository
    private let fileRefRepository: any FileRefRepository
    private let syncOperationRepository: any SyncOperationRepository
    private let now: @Sendable () -> Date
    /// Session generation; a run started before a logout persists nothing.
    private let sessionEpoch: SessionEpoch
    /// Told which FileRefs of an org were replaced or deleted on the server,
    /// so their offline copies can go (see `FileDownloadService.evict`).
    private let onFileRefsChanged: (@Sendable (_ orgId: String, _ ids: Set<String>) async -> Void)?

    /// In-flight per-semester syncs. Keyed by `"orgId::semesterId"` so
    /// the same semester from two different orgs runs independently
    /// (multi-tenant scenario), but two parallel callers for the same
    /// semester join the same `Task` instead of firing duplicate
    /// course-storms. Same pattern as in `EventSyncService` /
    /// `AnnouncementSyncService` / `MessageSyncService`. Without the
    /// join, `HomeCoverViewModel.load` and
    /// `AllFilesByCourseViewModel.load` triggered concurrently (tab
    /// switch + cold-start) each spun up a full semester pull, and
    /// even the per-call concurrency cap left two parallel pulls ×
    /// two in-flight courses = four URLSession slots busy with
    /// background work – the user's foreground "Verzeichnis" tap
    /// stayed queued.
    private var inFlightSemesterSyncs: [String: InFlightSemesterSync] = [:]

    /// One shared semester run and the callers still waiting for it.
    private struct InFlightSemesterSync {
        let task: Task<SemesterOutcome, Never>
        /// Waiters that were not cancelled yet. The run is unstructured, so
        /// a caller's cancellation does not reach it on its own; once every
        /// waiter gave up (a background run cut off by its watchdog), the
        /// run is cancelled too instead of pulling on unowned.
        var activeWaiters: Int
    }

    /// What a semester run delivered and whether it counts as done for the
    /// session: only a run in which at least one course came through may
    /// suppress the next pull.
    private struct SemesterOutcome {
        let diff: FileRefSyncDiff
        let completed: Bool
    }

    /// Per-app-session "already synced" tracker, keyed by
    /// `"orgId::semesterId"`. Earlier this set lived on each caller VM
    /// (`HomeCoverViewModel`, `AllFilesByCourseViewModel`) – but per-VM
    /// state means a tab switch from Home to Dateien fires a second
    /// full file-ref pull, because the new VM's set is empty. Lifting the tracker into
    /// the actor lets every caller share the same knowledge –
    /// idempotent across tabs. Pull-to-refresh passes `force: true` to
    /// clear the slot for that semester and force a fresh pull.
    private var syncedSemesters: Set<String> = []

    /// Courses whose folder list came back 403: the account has no file
    /// access there, so every further run would spend a request on the same
    /// answer. Keyed `orgId::courseId`, cleared with the session.
    private var forbiddenCourses: Set<String> = []

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "core.sync.file_refs"
    )

    /// Creates the service with a per-organization client provider and the local caches it updates.
    public init(
        clientProvider: @Sendable @escaping (String) async throws -> JsonApiClient,
        courseRepository: any CourseRepository,
        folderRepository: any FolderRepository,
        fileRefRepository: any FileRefRepository,
        syncOperationRepository: any SyncOperationRepository,
        now: @Sendable @escaping () -> Date = { Date() },
        sessionEpoch: SessionEpoch = .shared,
        onFileRefsChanged: (@Sendable (_ orgId: String, _ ids: Set<String>) async -> Void)? = nil
    ) {
        self.clientProvider = clientProvider
        self.onFileRefsChanged = onFileRefsChanged
        self.courseRepository = courseRepository
        self.folderRepository = folderRepository
        self.fileRefRepository = fileRefRepository
        self.syncOperationRepository = syncOperationRepository
        self.now = now
        self.sessionEpoch = sessionEpoch
    }

    // MARK: - Public sync

    /// Pulls all folders + FileRefs from the server in parallel for every
    /// course of the given semester, persists them, and returns a
    /// cumulative diff.
    /// Errors on individual courses do not interrupt the run – best-effort
    /// so a single 5xx course does not leave the whole widget empty.
    /// Course-specific errors are reported via the logger (no PII).
    @discardableResult
    public func syncSemester(
        orgId: String,
        semesterId: String,
        force: Bool = false
    ) async -> FileRefSyncDiff {
        let key = "\(orgId)::\(semesterId)"
        // Per-session dedup: if this semester has already been synced
        // successfully in this app session and the caller did not
        // request a force-refresh, return an empty diff. Pull-to-
        // refresh on either Home or Dateien passes `force: true` and
        // clears the slot for this semester so the next call really
        // pulls fresh data.
        if force {
            self.syncedSemesters.remove(key)
        } else if self.syncedSemesters.contains(key) {
            BootTimeline.shared.event(
                BootPhase.syncFileRef,
                info: "orgId=\(orgId) semesterId=\(semesterId) session-skip"
            )
            return await FileRefSyncDiff(isFirstRun: self.isFirstRun(orgId: orgId))
        }
        // Dedup: check-and-set runs synchronously inside the actor
        // (no awaits between) so concurrent callers race
        // deterministically – exactly one wins the slot, the rest
        // join the same Task. The `Task.value` await happens
        // *after* the slot is recorded.
        let task: Task<SemesterOutcome, Never>
        if var existing = self.inFlightSemesterSyncs[key] {
            BootTimeline.shared.event(
                BootPhase.syncFileRef,
                info: "orgId=\(orgId) semesterId=\(semesterId) joined-in-flight"
            )
            existing.activeWaiters += 1
            self.inFlightSemesterSyncs[key] = existing
            task = existing.task
        } else {
            let epoch = self.sessionEpoch.current
            task = Task<SemesterOutcome, Never> { [self] in
                await self.runSemesterSync(orgId: orgId, semesterId: semesterId, epoch: epoch)
            }
            self.inFlightSemesterSyncs[key] = InFlightSemesterSync(task: task, activeWaiters: 1)
        }
        let outcome = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            Task { await self.waiterCancelled(key: key, task: task) }
        }
        if self.inFlightSemesterSyncs[key]?.task == task {
            self.inFlightSemesterSyncs[key] = nil
        }
        // A run without a single successful course (offline, cancelled,
        // signed out) must not suppress the next pull of the session.
        if outcome.completed {
            self.syncedSemesters.insert(key)
        }
        return outcome.diff
    }

    /// Cancels the shared run once its last waiter is cancelled.
    private func waiterCancelled(key: String, task: Task<SemesterOutcome, Never>) {
        guard var entry = self.inFlightSemesterSyncs[key], entry.task == task else { return }
        entry.activeWaiters -= 1
        if entry.activeWaiters > 0 {
            self.inFlightSemesterSyncs[key] = entry
            return
        }
        // Dropped from the slot map, so the next caller starts a fresh run
        // instead of joining the cancelled one.
        self.inFlightSemesterSyncs[key] = nil
        task.cancel()
    }

    private func runSemesterSync(
        orgId: String,
        semesterId: String,
        epoch: SessionEpoch.Token
    ) async -> SemesterOutcome {
        let timelineToken = BootTimeline.shared.beginInterval(
            BootPhase.syncFileRef,
            info: "orgId=\(orgId) semesterId=\(semesterId)"
        )
        defer { BootTimeline.shared.endInterval(timelineToken) }

        let allCourses = await (try? self.courseRepository.all(forOrgId: orgId)) ?? []
        let courses = allCourses.filter { $0.semesterId == semesterId }
        guard courses.isNotEmpty else {
            // Nothing pulled, so nothing is known: stamping the run here
            // would let the first real pull report the whole stock as new.
            return await SemesterOutcome(
                diff: FileRefSyncDiff(isFirstRun: self.isFirstRun(orgId: orgId)),
                completed: false
            )
        }

        let firstRun = await isFirstRun(orgId: orgId)

        let own = await self.ownCourses(orgId: orgId)
        let courseIds = courses.map(\.id).filter { courseId in
            // Not a member → no file area to read, and the request would
            // only earn a 403. An unavailable membership list is no reason
            // to skip everything, so it falls through to the cached set.
            if let own, own.contains(courseId) == false { return false }
            return self.forbiddenCourses.contains("\(orgId)::\(courseId)") == false
        }
        var aggregate = FileRefSyncDiff(isFirstRun: firstRun)
        var anySucceeded = false
        await withTaskGroup(of: CourseOutcome.self) { group in
            // Bounded worker pool: keep at most `maxInflight` course
            // syncs in the air. Without the cap, a semester with ~20
            // courses fires 20 concurrent course pulls, each fanning
            // out to N folder pulls – `URLSession.shared`'s default
            // `httpMaximumConnectionsPerHost = 4` saturates instantly
            // and the user's foreground course-detail tap (e.g. the
            // "Verzeichnis" view) stalls behind the storm. Capping at
            // 2 leaves two slots free for user-initiated traffic;
            // total semester sync runtime stays comparable because
            // the Stud.IP backend is single-DB-connection per request
            // and serialises beyond ~3 parallel callers anyway.
            let maxInflight = Self.semesterSyncConcurrency
            var nextIndex = 0
            let initialBatch = min(maxInflight, courseIds.count)
            for _ in 0 ..< initialBatch {
                let courseId = courseIds[nextIndex]
                nextIndex += 1
                group.addTask {
                    await self.syncCourseInternal(
                        orgId: orgId,
                        courseId: courseId,
                        firstRun: firstRun,
                        epoch: epoch
                    )
                }
            }
            while let partial = await group.next() {
                aggregate = aggregate.merged(with: partial.diff)
                anySucceeded = anySucceeded || partial.succeeded
                // A cancelled run (watchdog, logout) starts no further course.
                if nextIndex < courseIds.count, Task.isCancelled == false {
                    let courseId = courseIds[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        await self.syncCourseInternal(
                            orgId: orgId,
                            courseId: courseId,
                            firstRun: firstRun,
                            epoch: epoch
                        )
                    }
                }
            }
        }

        // Only a run in which a course came through ends the first run: an
        // offline attempt stamped here would make the next online run
        // announce every existing file as new.
        guard anySucceeded, self.sessionEpoch.isCurrent(epoch) else {
            return SemesterOutcome(diff: aggregate, completed: false)
        }
        await self.markRunCompleted(orgId: orgId)
        return SemesterOutcome(diff: aggregate, completed: Task.isCancelled == false)
    }

    private static let semesterSyncConcurrency = 2

    /// Pulls all folders + FileRefs for a single course.
    /// Called per course in parallel by `syncSemester`, but can also be
    /// used directly (e.g. for a pull-to-refresh in the folder tree view
    /// that should only sync the current course).
    @discardableResult
    public func syncCourse(
        orgId: String,
        courseId: String
    ) async -> FileRefSyncDiff {
        let epoch = self.sessionEpoch.current
        let firstRun = await isFirstRun(orgId: orgId)
        let outcome = await syncCourseInternal(
            orgId: orgId,
            courseId: courseId,
            firstRun: firstRun,
            epoch: epoch
        )
        if outcome.succeeded, self.sessionEpoch.isCurrent(epoch) {
            await self.markRunCompleted(orgId: orgId)
        }
        return outcome.diff
    }

    /// One course's diff and whether its pull went through.
    private struct CourseOutcome {
        let diff: FileRefSyncDiff
        let succeeded: Bool
    }

    // MARK: - Internal

    /// Refs whose `parent-id` points to a folder we don't know about (hidden /
    /// permission-blocked root, or server omitted the relation) are dropped
    /// from the diff – `syncFolder` only prunes folders we list, so we cannot
    /// honour their server state safely.
    private static func groupByFolder(
        _ fileRefs: [FileRefResource],
        knownFolderIds: Set<String>
    ) -> [String: [FileRefResource]] {
        var refsByFolder: [String: [FileRefResource]] = [:]
        for resource in fileRefs {
            guard let parentId = resource.parentId, knownFolderIds.contains(parentId) else { continue }
            refsByFolder[parentId, default: []].append(resource)
        }
        return refsByFolder
    }

    /// The actual per-course pull. Reads the known IDs per folder **before**
    /// persisting, writes + prunes, and compares – that is how the diff is
    /// produced. Without the prior snapshot we could not distinguish
    /// "present" from "just arrived".
    private func syncCourseInternal(
        orgId: String,
        courseId: String,
        firstRun: Bool,
        epoch: SessionEpoch.Token
    ) async -> CourseOutcome {
        let failed = CourseOutcome(diff: FileRefSyncDiff(isFirstRun: firstRun), succeeded: false)
        do {
            let client = try await clientProvider(orgId)
            // A cancelled run (watchdog, logout) sends no further request.
            try Task.checkCancellation()
            let folders = try await self.loadAndUpsertFolders(
                orgId: orgId, courseId: courseId, client: client, epoch: epoch
            )

            // Stud.IP 6.2 exposes `GET /v1/courses/{id}/file-refs`
            // (RouteMap route 236 – `/v1/{type:courses|institutes|users}/{id}/file-refs`).
            // One request returns every FileRef of the course with
            // `relationships.parent.data.id` (decoded into
            // `FileRefResource.parentId`), so there is no fan-out of one
            // `/folders/{id}/file-refs` request per folder (~48 sequential
            // pulls per semester sync); one course-level pull suffices.
            let allFileRefs = try await collectAll(
                FileRefResource.self,
                at: "courses/\(courseId)/file-refs",
                client: client
            )

            let folderIds = Set(folders.map(\.id))
            let refsByFolder = Self.groupByFolder(allFileRefs, knownFolderIds: folderIds)

            // Only after both collections came through: a failed file-ref
            // pull must not have deleted anything. A run cancelled up to
            // here deletes nothing either; past this point only local writes
            // follow, and they run to the end so that `onFileRefsChanged`
            // hears of every file they touched.
            try Task.checkCancellation()
            var accumulator = FolderDiffAccumulator()
            try await self.pruneDeletedFolders(
                courseId: courseId, orgId: orgId, keeping: folderIds, epoch: epoch, into: &accumulator
            )
            for folder in folders {
                try await self.syncFolder(
                    folder,
                    orgId: orgId,
                    folderResources: refsByFolder[folder.id] ?? [],
                    epoch: epoch,
                    into: &accumulator
                )
            }

            let coursesAffected: Set<String> =
                (accumulator.newIds.isEmpty && accumulator.updatedIds.isEmpty) ? [] : [courseId]

            let diff = FileRefSyncDiff(
                newFileRefIds: accumulator.newIds,
                updatedFileRefIds: accumulator.updatedIds,
                removedFileRefIds: accumulator.removedIds,
                coursesAffectedByAddOrUpdate: coursesAffected,
                isFirstRun: firstRun
            )
            let changed = accumulator.updatedIds.union(accumulator.removedIds)
            if changed.isNotEmpty, let onFileRefsChanged, self.sessionEpoch.isCurrent(epoch) {
                await onFileRefsChanged(orgId, changed)
            }
            return CourseOutcome(diff: diff, succeeded: true)
        } catch is CancellationError {
            return failed
        } catch {
            // Server / network error: best-effort, other courses continue.
            // Logger without PII.
            if let apiError = error as? JsonApiError, apiError.status == 403, self.sessionEpoch.isCurrent(epoch) {
                // No file access here – remember it, so the next run in this
                // session spends no request on the same answer.
                self.forbiddenCourses.insert("\(orgId)::\(courseId)")
            }
            Self.logger.error(
                "syncCourse(\(courseId, privacy: .private(mask: .hash))) failed – \(error.localizedDescription, privacy: .public)"
            )
            return failed
        }
    }

    /// The user's own course ids. `nil` when the membership list is
    /// unavailable – the caller then works with the cached course set as
    /// before. The collection itself is held by the client, which shares it
    /// with the other consumers.
    private func ownCourses(orgId: String) async -> Set<String>? {
        do {
            let client = try await self.clientProvider(orgId)
            let userId = try await client.currentUserId()
            let memberships = try await client.ownCourseMemberships()
            let ids = Set(OwnCourseMembershipIndex.byCourseId(memberships, userId: userId).keys)
            guard ids.isNotEmpty else { return nil }
            return ids
        } catch {
            Self.logger.debug(
                "own memberships unavailable – syncing the cached course set: \(error.localizedDescription, privacy: .public)"
            )
            return nil
        }
    }

    /// Pulls the folder list for one course and upserts it locally.
    private func loadAndUpsertFolders(
        orgId: String,
        courseId: String,
        client: JsonApiClient,
        epoch: SessionEpoch.Token
    ) async throws -> [Folder] {
        let folderResources = try await collectAll(
            FolderResource.self,
            at: "courses/\(courseId)/folders",
            client: client
        )
        let folders = folderResources.map {
            Folder.from(resource: $0, orgId: orgId)
        }
        // Signed out while the pull ran: nothing of it may be stored.
        try self.sessionEpoch.check(epoch)
        try await self.folderRepository.upsertAll(folders)
        return folders
    }

    /// Removes the course's folders the server no longer lists, together
    /// with their FileRefs. The folder list is complete (all levels, one
    /// collection), so a folder missing from it was deleted or hidden on the
    /// server. Its FileRefs count as removed.
    private func pruneDeletedFolders(
        courseId: String,
        orgId: String,
        keeping folderIds: Set<String>,
        epoch: SessionEpoch.Token,
        into accumulator: inout FolderDiffAccumulator
    ) async throws {
        try self.sessionEpoch.check(epoch)
        let removedFolders = try await self.folderRepository.pruneRange(courseId, orgId: orgId, keepingIds: folderIds)
        for folderId in removedFolders {
            let orphans = await (try? self.fileRefRepository.forFolder(folderId, orgId: orgId)) ?? []
            try await self.fileRefRepository.pruneFolder(folderId, orgId: orgId, keepingIds: [])
            accumulator.removedIds.formUnion(orphans.map(\.id))
        }
    }

    /// Pre-pull snapshot + per-folder diff. Mutates the accumulator
    /// in place so the caller can fold per-folder results into the
    /// per-course summary. Resources come pre-fetched from the
    /// course-level `/courses/{id}/file-refs` call in
    /// ``syncCourseInternal`` and are already filtered by `parentId`.
    private func syncFolder(
        _ folder: Folder,
        orgId: String,
        folderResources: [FileRefResource],
        epoch: SessionEpoch.Token,
        into accumulator: inout FolderDiffAccumulator
    ) async throws {
        let beforeRefs = await (try? self.fileRefRepository.forFolder(folder.id, orgId: orgId)) ?? []
        let beforeMap = Dictionary(uniqueKeysWithValues: beforeRefs.map { ($0.id, $0) })

        let fileRefs = folderResources.compactMap {
            FileRef.from(resource: $0, orgId: orgId, folderId: folder.id)
        }
        let serverIds = Set(fileRefs.map(\.id))

        try self.sessionEpoch.check(epoch)
        try await self.fileRefRepository.upsertAll(fileRefs)
        try await self.fileRefRepository.pruneFolder(folder.id, orgId: orgId, keepingIds: serverIds)

        for ref in fileRefs {
            if let prior = beforeMap[ref.id] {
                // Update detection via `mkdate` / `chdate` drift; FileRef
                // carries `chdate` from `data.attributes.chdate`.
                if prior.chdate != ref.chdate || prior.mkdate != ref.mkdate {
                    accumulator.updatedIds.insert(ref.id)
                }
            } else {
                accumulator.newIds.insert(ref.id)
            }
        }
        let priorIds = Set(beforeMap.keys)
        accumulator.removedIds.formUnion(priorIds.subtracting(serverIds))
    }

    /// Per-course folding state for the per-folder diff loop.
    private struct FolderDiffAccumulator {
        var newIds: Set<String> = []
        var updatedIds: Set<String> = []
        var removedIds: Set<String> = []
    }

    /// `true` when no successful FileRef sync has ever completed for this
    /// org. Used for notification-spam protection: the first sync run is
    /// semantically a bootstrap, not an update event. The overview uses it to
    /// fetch the files once after a sign-in.
    public func isFirstRun(orgId: String) async -> Bool {
        let op = try? await syncOperationRepository.find(
            orgId: orgId,
            resource: .fileRefs
        )
        return (op?.lastSuccessAt) == nil
    }

    /// Writes the `lastSuccessAt` stamp for this org. Only after at least
    /// one course came through – see ``runSemesterSync(orgId:semesterId:epoch:)``.
    private func markRunCompleted(orgId: String) async {
        let stamp = self.now()
        let prior = try? await syncOperationRepository.find(
            orgId: orgId,
            resource: .fileRefs
        )
        let merged = SyncOperation(
            orgId: orgId,
            resource: .fileRefs,
            lastSuccessAt: stamp,
            lastAttemptAt: stamp,
            filterUpdatedSince: stamp,
            status: .idle,
            failureReason: nil,
            failureCount: prior?.failureCount ?? 0
        )
        try? await self.syncOperationRepository.upsert(merged)
    }

    /// Follows `links.next` to the end and collects all resources of a
    /// collection. Identical to the helper in ``AllFilesByCourseViewModel``;
    /// intentionally copied (smaller than an extension surface) so callers
    /// in StudIpPlatform do not need the function.
    private func collectAll<R: JsonApiResource>(
        _ resource: R.Type,
        at path: String,
        client: JsonApiClient
    ) async throws -> [R] {
        // Without a size this paged in steps of 30: a course with a few
        // hundred files spent six serial round trips on its file list alone,
        // and a semester run added up to a minute.
        let attempted = await client.pageSize()
        let hold = ServerProblemHold()
        do {
            return try await hold.during {
                try await client.collectPages(R.self, at: path, pageSize: attempted)
            }
        } catch {
            // Courses are crawled concurrently: whoever loses the race gets
            // `false` from the demotion although its request failed for the
            // very same reason, so a changed size counts as a retry reason too.
            let lowered = await client.demotePageSize(after: error)
            let current = await client.pageSize()
            guard lowered || current != attempted else {
                await hold.release()
                throw error
            }
            return try await client.collectPages(R.self, at: path, pageSize: current)
        }
    }
}

// MARK: - Session

public extension FileRefSyncService {
    /// Cancels every in-flight run and clears the per-session tracking. A
    /// logout step that runs after the session epoch advanced and before
    /// the tenant wipe: awaiting the cancelled runs means none of them can
    /// still write once the store is empty, and the next sign-in into the
    /// same org pulls again instead of hitting the session skip.
    func reset() async {
        let running = self.inFlightSemesterSyncs.values.map(\.task)
        self.inFlightSemesterSyncs.removeAll()
        self.syncedSemesters.removeAll()
        self.forbiddenCourses.removeAll()
        for task in running {
            task.cancel()
        }
        for task in running {
            _ = await task.value
        }
        self.syncedSemesters.removeAll()
        self.forbiddenCourses.removeAll()
    }
}
