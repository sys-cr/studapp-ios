//
//  BackgroundSyncService.swift
//  StudIpPlatform / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  iOS `BGTaskScheduler` wiring + watchdog + notification pipeline for
//  background refresh.
//
//  Architecture:
//    - No own server push – we use `BGAppRefreshTask`, which iOS
//      schedules opportunistically.
//    - `ActivityNotificationPoller` reads the Stud.IP activity stream
//      since the previous run and posts at most one summary
//      notification. It covers new files too, so the file sync below
//      announces nothing of its own.
//    - The app's own step renews the sessions, their reminders and the
//      widget, so a cancelled session does not still remind.
//    - `FileRefSyncService` from `StudIpCore` then refreshes the
//      semester's file list for the offline cache (closure-wrap pattern
//      as with `ScheduleSyncService`).
//    - `BackgroundSyncSettings` decides whether the next task is
//      submitted at all (user opt-out).
//
//  Watchdog: hard cutoff at 25 s (``BackgroundTaskDeadline``) – iOS
//  grants `BGAppRefreshTask` <= 30 s, we leave 5 s reserve for cleanup.
//  At the deadline the sync is cancelled and the task is completed
//  without waiting for it to unwind. The repository is
//  last-write-wins-atomic per folder, so an aborted run leaves no
//  destroyed file list, only an incomplete one. Whoever finishes first –
//  the sync, the watchdog or the system's expiration handler – completes
//  the task; the others are no-ops (``BackgroundTaskCompletion``).
//
//  Platform note: `BGTaskScheduler` is iOS / tvOS only. On macOS
//  (the package build target, so `swift test` runs without a
//  simulator) this file compiles to empty (`#if` wrap).
//

#if canImport(BackgroundTasks) && (os(iOS) || os(tvOS))

    import BackgroundTasks
    import Foundation
    import OSLog
    import StudIpCore

    /// Orchestrates the background sync.
    ///
    /// Does **not** live as an actor – the `BGTaskScheduler.handler`
    /// closure runs on a background thread managed by iOS, and the service
    /// must be able to set `task.expirationHandler` synchronously there.
    /// `@unchecked Sendable`: instance properties are immutable `Sendable`
    /// references.
    public final class BackgroundSyncService: @unchecked Sendable {
        /// Renews the sessions of the site and what the app shows from them.
        public typealias RefreshUpcomingEvents = @Sendable (_ orgId: String, _ epoch: SessionEpoch.Token) async -> Void

        // MARK: - Dependencies

        private let fileRefSyncService: FileRefSyncService
        private let sessionStateRepository: any SessionStateRepository
        private let semesterRepository: any SemesterRepository
        private let activityPoller: ActivityNotificationPoller
        private let enrolmentPoller: EnrolmentNotificationPoller?
        private let refreshUpcomingEvents: RefreshUpcomingEvents?
        private let settings: BackgroundSyncSettings
        private let scheduler: any BGTaskSchedulerProtocol
        private let sessionEpoch: SessionEpoch
        private let now: @Sendable () -> Date

        /// Target interval for `BGAppRefreshTaskRequest.earliestBeginDate`
        /// unless the signed-in site asks for its own.
        /// iOS decides finally – the value is a hint, not a guarantee.
        /// 30 min is Apple's recommendation for "regular" refreshes; the
        /// "no polling under 5 min" rule is respected.
        public let earliestRefreshInterval: TimeInterval

        /// Hard cutoff of one refresh run: the sync is cancelled and the
        /// task completed unsuccessfully. iOS gives `BGAppRefreshTask`
        /// <= 30 s – we use 25 s so the cleanup stays inside the budget even
        /// when the system does not call the expiration handler.
        public let watchdogTimeout: TimeInterval

        /// Priority of a refresh run. Background work yields to everything
        /// else on the device; on a loaded machine it may not run for minutes,
        /// so a test that waits for a run picks a higher one.
        private let refreshPriority: TaskPriority

        private static let logger = Logger(
            subsystem: "de.studapp2.open",
            category: "platform.sync.background"
        )

        // MARK: - Init

        /// Creates the service with its sync, persistence and notification dependencies.
        public init(
            fileRefSyncService: FileRefSyncService,
            sessionStateRepository: any SessionStateRepository,
            semesterRepository: any SemesterRepository,
            activityPoller: ActivityNotificationPoller,
            enrolmentPoller: EnrolmentNotificationPoller? = nil,
            refreshUpcomingEvents: RefreshUpcomingEvents? = nil,
            settings: BackgroundSyncSettings,
            scheduler: any BGTaskSchedulerProtocol = BGTaskSchedulerAdapter(),
            earliestRefreshInterval: TimeInterval = 30 * 60,
            watchdogTimeout: TimeInterval = 25,
            refreshPriority: TaskPriority = .background,
            sessionEpoch: SessionEpoch = .shared,
            now: @Sendable @escaping () -> Date = { Date() }
        ) {
            self.fileRefSyncService = fileRefSyncService
            self.sessionStateRepository = sessionStateRepository
            self.semesterRepository = semesterRepository
            self.activityPoller = activityPoller
            self.enrolmentPoller = enrolmentPoller
            self.refreshUpcomingEvents = refreshUpcomingEvents
            self.settings = settings
            self.scheduler = scheduler
            self.earliestRefreshInterval = earliestRefreshInterval
            self.watchdogTimeout = watchdogTimeout
            self.refreshPriority = refreshPriority
            self.sessionEpoch = sessionEpoch
            self.now = now
        }

        // MARK: - Registration

        /// Registers the refresh-task handler with the system.
        ///
        /// **Must happen before `application(_:didFinishLaunchingWithOptions:)`
        /// returns** – Apple enforces this via `BGTaskSchedulerErrorDomain`
        /// `unavailable` if the identifier is not registered at submit time.
        /// In SwiftUI apps: invoke from the `init()` of the `@main` App
        /// struct.
        ///
        /// **Idempotent** per identifier: ``BGTaskSchedulerAdapter`` ignores a
        /// repeated registration, which Apple answers by terminating the app.
        public func register() {
            let refreshId = BackgroundSyncIdentifiers.appRefresh
            let registered = self.scheduler.register(
                forTaskWithIdentifier: refreshId,
                using: nil
            ) { [weak self] task in
                guard let self else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self.handleAppRefresh(task: task)
            }
            if registered == false {
                Self.logger.error(
                    "BGTaskScheduler.register failed for \(refreshId, privacy: .public) – identifier not in Info.plist?"
                )
            } else {
                Self.logger.info(
                    "BGTaskScheduler registered \(refreshId, privacy: .public)"
                )
            }
        }

        /// Submits a `BGAppRefreshTaskRequest` for `now +` the refresh
        /// interval: the site's when it names one, else
        /// ``earliestRefreshInterval`` (``BackgroundSyncSettings/refreshInterval(default:)``).
        /// No-op if the user has turned background sync off.
        public func scheduleNext() {
            guard self.settings.isBackgroundSyncEnabled else {
                Self.logger.info("scheduleNext skipped – User opted out.")
                return
            }
            let request = BGAppRefreshTaskRequest(
                identifier: BackgroundSyncIdentifiers.appRefresh
            )
            let interval = self.settings.refreshInterval(default: self.earliestRefreshInterval)
            request.earliestBeginDate = self.now().addingTimeInterval(interval)
            do {
                try self.scheduler.submit(request)
                Self.logger.info(
                    """
                    BGAppRefreshTaskRequest submitted, \
                    earliestBeginDate=\(request.earliestBeginDate?.description ?? "nil", privacy: .public)
                    """
                )
            } catch {
                Self.logger.error(
                    "BGAppRefreshTaskRequest submit failed – \(error.localizedDescription, privacy: .public)"
                )
            }
        }

        // MARK: - Background

        /// Handler closure that iOS passes to our registered task. Takes
        /// care of watchdog, sync, notification and the next submission.
        private func handleAppRefresh(task: any BGTaskProtocol) {
            Self.logger.info("BGAppRefreshTask fired.")

            // Setup: queue the next schedule immediately – if we forget it
            // we never get another BG tick (Apple docs recommendation).
            self.scheduleNext()

            let completion = BackgroundTaskCompletion { success in
                task.setTaskCompleted(success: success)
            }
            let timeout = self.watchdogTimeout
            let work = Task.detached(priority: self.refreshPriority) { [weak self] in
                guard let self else {
                    completion.complete(success: false)
                    return
                }
                let outcome = await BackgroundTaskDeadline.run(timeout: timeout) {
                    await self.runOneCycle()
                }
                if outcome == .timedOut {
                    Self.logger.warning("BG cycle hit the \(timeout, privacy: .public) s watchdog – aborted.")
                }
                completion.complete(success: outcome.succeeded)
            }

            task.expirationHandler = {
                Self.logger.warning("BGAppRefreshTask expired – aborting.")
                // Reaches the sync through the deadline's cancellation
                // forwarding; the task is completed here, not after the
                // sync unwound.
                work.cancel()
                completion.complete(success: false)
            }
        }

        /// One refresh: announce what is new in the activity stream, then
        /// sync the current semester's files for the offline cache.
        /// Returns whether the run counts as successful for the system.
        func runOneCycle() async -> Bool {
            // Nobody is looking: a failed request must not greet the person
            // with a notice when they open the app.
            await ServerProblemHold.silently { await self.runCycle() }
        }

        private func runCycle() async -> Bool {
            guard self.settings.isBackgroundSyncEnabled else {
                Self.logger.info("BG cycle skipped – user opted out.")
                return true
            }
            let epoch = self.sessionEpoch.current
            let stored: SessionState?
            do {
                stored = try await self.sessionStateRepository.loadCurrentSession()
            } catch {
                Self.logger
                    .error("BG cycle skipped – session unreadable: \(error.localizedDescription, privacy: .public)")
                return true
            }
            guard let session = stored else {
                // Signed out: nothing to refresh until the next sign-in,
                // which submits a request again.
                self.scheduler.cancel(taskRequestWithIdentifier: BackgroundSyncIdentifiers.appRefresh)
                Self.logger.info("BG cycle skipped – no active session.")
                return true
            }

            guard let news = await self.announceNews(orgId: session.orgId, epoch: epoch) else { return false }

            // Before the file sync as well: a reminder of a cancelled session
            // sends someone to a closed door.
            await self.refreshUpcomingEvents?(session.orgId, epoch)
            guard self.sessionEpoch.isCurrent(epoch) else { return false }

            guard let semesterId = await self.currentSemesterId(orgId: session.orgId) else {
                Self.logger.info(
                    """
                    BG cycle done – \(news, privacy: .public), no semester to sync.
                    """
                )
                return Task.isCancelled == false
            }
            // Forced: the per-session skip belongs to a foreground process
            // that may still be alive, and would otherwise turn every
            // background run in it into a no-op.
            let diff = await fileRefSyncService.syncSemester(
                orgId: session.orgId,
                semesterId: semesterId,
                force: true
            )
            guard self.sessionEpoch.isCurrent(epoch) else { return false }
            let completed = Task.isCancelled == false
            if completed {
                self.settings.lastSyncAt = self.now()
            }

            Self.logger.info(
                """
                BG cycle done – \(news, privacy: .public) \
                newFiles=\(diff.newFileRefIds.count, privacy: .public) \
                updatedFiles=\(diff.updatedFileRefIds.count, privacy: .public) \
                firstRun=\(diff.isFirstRun, privacy: .public)
                """
            )
            return completed
        }

        /// Posts what is new and returns the outcomes for the log, `nil` when
        /// the session ended meanwhile.
        private func announceNews(orgId: String, epoch: SessionEpoch.Token) async -> String? {
            // First: it is cheap, and it is what the person sees. A file
            // sync cut off by the watchdog must not cost the notification.
            let activity = await self.activityPoller.poll(orgId: orgId, epoch: epoch)
            guard self.sessionEpoch.isCurrent(epoch) else { return nil }

            // Second, and before the file sync: it reads one collection at
            // most once a day and often answers from the client's cache,
            // while a place in a course is news the person waits for.
            let enrolment = await self.enrolmentPoller?.poll(orgId: orgId, epoch: epoch)
                ?? .nothingTracked
            guard self.sessionEpoch.isCurrent(epoch) else { return nil }
            return "activity=\(activity.description) enrolment=\(enrolment.description)"
        }

        // MARK: - Helpers

        /// The semester the file sync covers: the current one from the
        /// local cache, else the latest – `nil` before the first semester
        /// sync.
        private func currentSemesterId(orgId: String) async -> String? {
            let semesters = await (try? self.semesterRepository.all(forOrgId: orgId)) ?? []
            return (semesters.first(where: { $0.isCurrent }) ?? semesters.last)?.id
        }
    }

    // MARK: - Test seams

    /// Minimal protocol over `BGTaskScheduler`. Allows a fake scheduler in
    /// unit tests – `BGTaskScheduler.shared` is a singleton and not
    /// stubbable.
    public protocol BGTaskSchedulerProtocol: AnyObject, Sendable {
        @discardableResult
        func register(
            forTaskWithIdentifier identifier: String,
            using queue: DispatchQueue?,
            launchHandler: @Sendable @escaping (any BGTaskProtocol) -> Void
        ) -> Bool

        func submit(_ taskRequest: BGTaskRequest) throws

        func cancel(taskRequestWithIdentifier identifier: String)
    }

    /// Minimal protocol over `BGTask`. Mirrors the two properties + two
    /// methods we actually use – avoids subclassing `BGTask` in tests
    /// (Apple did not make the init public).
    public protocol BGTaskProtocol: AnyObject {
        var expirationHandler: (() -> Void)? { get set }
        func setTaskCompleted(success: Bool)
    }

    extension BGTask: BGTaskProtocol {}

    /// Adapter over `BGTaskScheduler` with conformance to
    /// ``BGTaskSchedulerProtocol``.
    ///
    /// **Why a wrapper type instead of a direct conformance extension on
    /// `BGTaskScheduler`?** A conformance extension would have to define
    /// the `register(forTaskWithIdentifier:using:launchHandler:)` method
    /// – which has **the same argument list** as Apple's original
    /// `BGTaskScheduler.register(forTaskWithIdentifier:using:launchHandler:)`,
    /// only with a different closure type (`(any BGTaskProtocol) -> Void`
    /// vs. Apple's `(BGTask) -> Void`). For an internal call like
    /// `register(forTaskWithIdentifier: id, using: q) { task in ... }`
    /// (trailing closure without an explicit closure type annotation) the
    /// Swift resolver usually picks the **own** method (extension lookup
    /// bias) → **infinite recursion → stack overflow →
    /// `EXC_BAD_ACCESS`**.
    ///
    /// This wrapper avoids that because it delegates to a different class
    /// (`BGTaskScheduler.shared`) – no method ambiguity possible.
    /// `@unchecked Sendable`: immutable wrapper around the thread-safe
    /// `BGTaskScheduler` singleton.
    public final class BGTaskSchedulerAdapter: BGTaskSchedulerProtocol, @unchecked Sendable {
        private let underlying: BGTaskScheduler

        /// Identifiers registered with the system in this process. Apple's
        /// `BGTaskScheduler` **terminates the app** on a duplicate
        /// registration of the same identifier (bare `mach_msg2_trap`
        /// frame, no Swift stack). Impossible in the normal lifecycle, but
        /// it does happen in the simulator with hot reload, preview tooling
        /// or a multi-window reattach. Static, because the system scheduler
        /// is a singleton too; guarded by `registeredLock`.
        private static var registered: Set<String> = []
        private static let registeredLock = NSLock()

        /// What this process registered with the system – lets the app's
        /// tests check the launch wiring against `Info.plist`.
        public static var registeredIdentifiers: Set<String> {
            self.registeredLock.lock()
            defer { self.registeredLock.unlock() }
            return self.registered
        }

        /// Wraps the given scheduler, by default the shared one.
        public init(_ underlying: BGTaskScheduler = .shared) {
            self.underlying = underlying
        }

        /// Registers the launch handler for the task identifier with the underlying scheduler.
        @discardableResult
        public func register(
            forTaskWithIdentifier identifier: String,
            using queue: DispatchQueue?,
            launchHandler: @Sendable @escaping (any BGTaskProtocol) -> Void
        ) -> Bool {
            Self.registeredLock.lock()
            defer { Self.registeredLock.unlock() }
            guard Self.registered.contains(identifier) == false else { return true }
            let accepted = self.underlying.register(
                forTaskWithIdentifier: identifier,
                using: queue
            ) { task in
                launchHandler(task)
            }
            if accepted {
                Self.registered.insert(identifier)
            }
            return accepted
        }

        /// Submits the task request to the underlying scheduler.
        public func submit(_ taskRequest: BGTaskRequest) throws {
            try self.underlying.submit(taskRequest)
        }

        /// Withdraws a submitted request.
        public func cancel(taskRequestWithIdentifier identifier: String) {
            self.underlying.cancel(taskRequestWithIdentifier: identifier)
        }
    }

#endif
