//
//  BackgroundSyncServiceTests.swift
//  StudIpPlatformTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Drives the refresh handler through a spy scheduler: which identifiers get
//  registered, that the next request is submitted, and that the task is
//  completed exactly once whether the run ends, the watchdog fires or the
//  system expires it – and that a signed-in run polls the activity stream
//  rather than announcing files itself. iOS only, like `BGTaskScheduler`.
//

#if canImport(BackgroundTasks) && os(iOS)

    import BackgroundTasks
    import StudIpCore
    @testable import StudIpPlatform
    import UserNotifications
    import XCTest

    final class BackgroundSyncServiceTests: XCTestCase {
        private var defaults: UserDefaults!
        private var suiteName: String!
        /// The services under test. The launch handler holds its service
        /// weakly (the app keeps it alive); a service only the expression
        /// `makeService(...).register()` referenced was gone before the
        /// handler fired, and the handler reported a failed run instead.
        private var services: [BackgroundSyncService] = []

        override func setUp() {
            super.setUp()
            self.suiteName = "test.de.studapp2.open.bg-sync-service.\(UUID().uuidString)"
            self.defaults = UserDefaults(suiteName: self.suiteName)
        }

        override func tearDown() {
            self.defaults.removePersistentDomain(forName: self.suiteName)
            self.defaults = nil
            self.services.removeAll()
            super.tearDown()
        }

        // MARK: - Registration

        func test_register_registersEveryIdentifier() {
            let scheduler = SpyScheduler()
            self.makeService(scheduler: scheduler).register()

            XCTAssertEqual(
                scheduler.registeredIdentifiers,
                [BackgroundSyncIdentifiers.appRefresh]
            )
        }

        func test_refresh_submitsTheNextRequest() async throws {
            let scheduler = SpyScheduler()
            // Stuck, so the answer cannot depend on how far the cycle got.
            let sessions = StubSessionRepository(mode: .stuck)
            self.makeService(scheduler: scheduler, sessions: sessions).register()

            try scheduler.fire(BackgroundSyncIdentifiers.appRefresh, task: FakeTask())

            XCTAssertEqual(scheduler.submittedIdentifiers, [BackgroundSyncIdentifiers.appRefresh])
            await sessions.release()
        }

        // MARK: - Completion

        func test_refresh_withoutSession_completesSuccessfullyOnce() async throws {
            let scheduler = SpyScheduler()
            let task = FakeTask()
            self.makeService(scheduler: scheduler, sessions: StubSessionRepository(mode: .signedOut)).register()

            try scheduler.fire(BackgroundSyncIdentifiers.appRefresh, task: task)
            try await task.waitForCompletion()
            task.expirationHandler?()

            XCTAssertEqual(task.completions, [true], "a late expiration must not complete a second time")
            XCTAssertEqual(scheduler.submittedIdentifiers, [], "signed out: iOS need not wake the app again")
        }

        /// The session read never returns and ignores cancellation – the
        /// watchdog still ends the task inside its budget.
        func test_refresh_stuckRun_isCompletedByWatchdog() async throws {
            let scheduler = SpyScheduler()
            let task = FakeTask()
            let sessions = StubSessionRepository(mode: .stuck)
            self.makeService(scheduler: scheduler, sessions: sessions, watchdogTimeout: 0.1).register()

            try scheduler.fire(BackgroundSyncIdentifiers.appRefresh, task: task)
            try await task.waitForCompletion()
            task.expirationHandler?()

            XCTAssertEqual(task.completions, [false])
            await sessions.release()
        }

        func test_refresh_expiration_completesOnceWithFailure() async throws {
            let scheduler = SpyScheduler()
            let task = FakeTask()
            let sessions = StubSessionRepository(mode: .stuck)
            self.makeService(scheduler: scheduler, sessions: sessions).register()

            try scheduler.fire(BackgroundSyncIdentifiers.appRefresh, task: task)
            let expire = try XCTUnwrap(task.expirationHandler)
            expire()
            // The run unwinds after the expiration; it must not report again.
            await sessions.release()
            try await Task.sleep(nanoseconds: 200_000_000)

            XCTAssertEqual(task.completions, [false])
        }

        // MARK: - Cycle

        func test_cycle_signedIn_pollsTheActivityStream() async {
            let polls = PollCounter()
            let service = self.makeService(
                scheduler: SpyScheduler(),
                sessions: StubSessionRepository(mode: .signedIn),
                fetch: { _, _, _ in
                    await polls.increment()
                    return []
                }
            )
            BackgroundSyncSettings(defaults: self.defaults).areNotificationsEnabled = true
            BackgroundSyncSettings(defaults: self.defaults)
                .setLastActivityPoll(Date().addingTimeInterval(-600), forOrgId: StubSessionRepository.orgId)

            let succeeded = await service.runOneCycle()

            XCTAssertTrue(succeeded)
            let count = await polls.count
            XCTAssertEqual(count, 1)
        }

        /// Reminders and the widget must not wait for the app to be opened.
        func test_cycle_renewsTheUpcomingEvents_onlyWithBackgroundSyncOn() async {
            let renewals = PollCounter()
            let service = self.makeService(
                scheduler: SpyScheduler(),
                sessions: StubSessionRepository(mode: .signedIn),
                refreshUpcomingEvents: { orgId, _ in
                    XCTAssertEqual(orgId, StubSessionRepository.orgId)
                    await renewals.increment()
                }
            )
            _ = await service.runOneCycle()
            BackgroundSyncSettings(defaults: self.defaults).isBackgroundSyncEnabled = false
            _ = await service.runOneCycle()

            let count = await renewals.count
            XCTAssertEqual(count, 1)
        }

        func test_cycle_backgroundSyncOff_pollsNothing() async {
            let polls = PollCounter()
            let service = self.makeService(
                scheduler: SpyScheduler(),
                sessions: StubSessionRepository(mode: .signedIn),
                fetch: { _, _, _ in
                    await polls.increment()
                    return []
                }
            )
            let settings = BackgroundSyncSettings(defaults: self.defaults)
            settings.isBackgroundSyncEnabled = false
            settings.areNotificationsEnabled = true
            settings.setLastActivityPoll(Date().addingTimeInterval(-600), forOrgId: StubSessionRepository.orgId)

            _ = await service.runOneCycle()

            let count = await polls.count
            XCTAssertEqual(count, 0)
        }

        // MARK: - Fixtures

        /// The default watchdog outlasts every wait of these tests, so only a
        /// test that shortens it sees it fire.
        private func makeService(
            scheduler: SpyScheduler,
            sessions: StubSessionRepository = StubSessionRepository(mode: .signedOut),
            watchdogTimeout: TimeInterval = 600,
            refreshUpcomingEvents: BackgroundSyncService.RefreshUpcomingEvents? = nil,
            fetch: @escaping ActivityNotificationPoller.Fetch = { _, _, _ in nil }
        ) -> BackgroundSyncService {
            let controller = PersistenceController(inMemory: true)
            let courses = CoreDataCourseRepository(controller: controller)
            let settings = BackgroundSyncSettings(defaults: self.defaults)
            let epoch = SessionEpoch()
            let service = BackgroundSyncService(
                fileRefSyncService: FileRefSyncService(
                    clientProvider: { _ in throw CancellationError() },
                    courseRepository: courses,
                    folderRepository: CoreDataFolderRepository(controller: controller),
                    fileRefRepository: CoreDataFileRefRepository(controller: controller),
                    syncOperationRepository: CoreDataSyncOperationRepository(controller: controller)
                ),
                sessionStateRepository: sessions,
                semesterRepository: CoreDataSemesterRepository(controller: controller),
                activityPoller: ActivityNotificationPoller(
                    fetch: fetch,
                    dispatcher: NotificationDispatcher(
                        center: FakeNotificationCenter(),
                        courseRepository: courses,
                        strings: markerNotificationStrings
                    ),
                    settings: settings,
                    sessionEpoch: epoch
                ),
                refreshUpcomingEvents: refreshUpcomingEvents,
                settings: settings,
                scheduler: scheduler,
                watchdogTimeout: watchdogTimeout,
                refreshPriority: .userInitiated,
                sessionEpoch: epoch
            )
            self.services.append(service)
            return service
        }
    }

    // MARK: - Test doubles

    /// Records registrations and submissions and can fire a launch handler.
    private final class SpyScheduler: BGTaskSchedulerProtocol, @unchecked Sendable {
        private let lock = NSLock()
        private var handlers: [String: @Sendable (any BGTaskProtocol) -> Void] = [:]
        private var submitted: [String] = []

        var registeredIdentifiers: Set<String> {
            self.lock.withLock { Set(self.handlers.keys) }
        }

        var submittedIdentifiers: [String] {
            self.lock.withLock { self.submitted }
        }

        func register(
            forTaskWithIdentifier identifier: String,
            using _: DispatchQueue?,
            launchHandler: @Sendable @escaping (any BGTaskProtocol) -> Void
        ) -> Bool {
            self.lock.withLock { self.handlers[identifier] = launchHandler }
            return true
        }

        func submit(_ taskRequest: BGTaskRequest) throws {
            self.lock.withLock { self.submitted.append(taskRequest.identifier) }
        }

        func cancel(taskRequestWithIdentifier identifier: String) {
            self.lock.withLock { self.submitted.removeAll { $0 == identifier } }
        }

        func fire(_ identifier: String, task: FakeTask) throws {
            let handler = try XCTUnwrap(self.lock.withLock { self.handlers[identifier] })
            handler(task)
        }
    }

    /// Stands in for `BGTask`; records every completion.
    private final class FakeTask: BGTaskProtocol, @unchecked Sendable {
        private let lock = NSLock()
        private var recorded: [Bool] = []
        private var handler: (() -> Void)?

        var expirationHandler: (() -> Void)? {
            get { self.lock.withLock { self.handler } }
            set { self.lock.withLock { self.handler = newValue } }
        }

        var completions: [Bool] {
            self.lock.withLock { self.recorded }
        }

        func setTaskCompleted(success: Bool) {
            self.lock.withLock { self.recorded.append(success) }
        }

        /// Polls until the task is completed. Throws when that never happens:
        /// going on would let the expiration handler a test calls next report
        /// in place of the run.
        func waitForCompletion(timeout: Duration = .seconds(60)) async throws {
            let deadline = ContinuousClock.now + timeout
            while self.completions.isEmpty {
                guard ContinuousClock.now < deadline else { throw NotCompleted() }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
        }

        struct NotCompleted: Error {}
    }

    /// Session store that is signed in or out, or whose read hangs until
    /// released – without honouring cancellation, like a stuck store would.
    private actor StubSessionRepository: SessionStateRepository {
        enum Mode {
            case signedIn
            case signedOut
            case stuck
        }

        static let orgId = "org"

        private let mode: Mode
        private var waiters: [CheckedContinuation<Void, Never>] = []
        private var released = false

        init(mode: Mode) {
            self.mode = mode
        }

        func release() {
            self.released = true
            self.waiters.forEach { $0.resume() }
            self.waiters.removeAll()
        }

        func loadCurrentSession() async throws -> SessionState? {
            if self.mode == .stuck, self.released == false {
                await withCheckedContinuation { self.waiters.append($0) }
            }
            guard self.mode == .signedIn else { return nil }
            return SessionState(
                orgId: Self.orgId,
                loggedInAt: Date(),
                lastForegroundAt: Date(),
                orgSnapshot: Data()
            )
        }

        func save(_: SessionState) async throws {}
        func updateLastForegroundAt(_: Date) async throws {}
        func updateLastBackgroundedAt(_: Date) async throws {}
        func updateLastSessionDidShowHomeAt(_: Date) async throws {}
        func clearCurrentSession() async throws {}
    }

    /// Counts stream reads.
    private actor PollCounter {
        private(set) var count = 0

        func increment() {
            self.count += 1
        }
    }

#endif
