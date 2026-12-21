//
//  FileRefSyncSessionResetTests.swift
//  StudIpCore / Tests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  `FileRefSyncService` keeps a per-app-session "already synced" set so a
//  tab switch does not re-run a full semester pull. The service is a
//  process-wide singleton, so that set survives a sign-out: without
//  `reset()` the next sign-in would skip the pull and leave the
//  files tab empty until the app restarts. These tests pin the reset,
//  the first-run stamp and what a logout or cancellation mid-run leaves.
//

@testable import StudIpCore
import XCTest

final class FileRefSyncSessionResetTests: StudIpTestCase {
    private static let orgId = "dev"
    private static let semesterId = "sem-1"

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
        EmptyServer.userId = "u-1"
        EmptyServer.install()
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    // MARK: - Session skip

    /// Second call in the same session is served from the session cache –
    /// the baseline the reset has to invalidate.
    func test_syncSemester_secondCallInSameSession_isSkipped() async {
        let courses = CountingCourseRepository()
        let service = self.makeService(courses: courses)

        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId)
        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId)

        let calls = await courses.allCallCount
        XCTAssertEqual(calls, 1, "The repeat call must not hit the pull path")
    }

    /// An offline run brought nothing, so it must not arm the skip.
    func test_syncSemester_failedRun_doesNotArmSessionSkip() async {
        EmptyServer.install(status: 500)
        let courses = CountingCourseRepository()
        let service = self.makeService(courses: courses)

        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId)
        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId)

        let calls = await courses.allCallCount
        XCTAssertEqual(calls, 2)
    }

    /// The background refresh forces its pull: a process that is still
    /// alive from the foreground must not answer it from the session skip.
    func test_syncSemester_force_bypassesSessionSkip() async {
        let courses = CountingCourseRepository()
        let service = self.makeService(courses: courses)

        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId)
        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId, force: true)

        let calls = await courses.allCallCount
        XCTAssertEqual(calls, 2)
    }

    // MARK: - Reset

    func test_syncSemester_afterReset_pullsAgain() async {
        let courses = CountingCourseRepository()
        let service = self.makeService(courses: courses)

        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId)
        await service.reset()
        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId)

        let calls = await courses.allCallCount
        XCTAssertEqual(calls, 2, "After a reset the next sign-in must pull again")
    }

    // MARK: - First run

    /// An offline first run must not end the first run: otherwise the next
    /// online run reports the whole stock as new files.
    func test_failedRun_doesNotMarkRunCompleted() async {
        EmptyServer.install(status: 500)
        let operations = StubSyncOperationRepository()
        let service = self.makeService(operations: operations)

        let diff = await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId)

        XCTAssertTrue(diff.isFirstRun)
        let stamped = await operations.upsertCount
        XCTAssertEqual(stamped, 0)
        let next = await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId, force: true)
        XCTAssertTrue(next.isFirstRun, "the run after an offline attempt is still the first")
    }

    func test_successfulRun_marksRunCompleted() async {
        let operations = StubSyncOperationRepository()
        let service = self.makeService(operations: operations)

        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId)
        let next = await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId, force: true)

        XCTAssertFalse(next.isFirstRun)
    }

    func test_noCourses_doesNotMarkRunCompleted() async {
        let operations = StubSyncOperationRepository()
        let service = self.makeService(courses: CountingCourseRepository(courses: []), operations: operations)

        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId)

        let stamped = await operations.upsertCount
        XCTAssertEqual(stamped, 0)
    }

    // MARK: - Logout and cancellation

    func test_logoutDuringSync_persistsNothing() async {
        let epoch = SessionEpoch()
        let gate = SyncGate()
        let folders = StubFolderRepository()
        let operations = StubSyncOperationRepository()
        let service = self.makeService(operations: operations, folders: folders, epoch: epoch, gate: gate)

        let run = Task { await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId) }
        await gate.reached()
        epoch.advance()
        await gate.open()
        _ = await run.value

        let folderWrites = await folders.upsertCount
        let stamped = await operations.upsertCount
        XCTAssertEqual(folderWrites, 0, "a run started before the logout must not write")
        XCTAssertEqual(stamped, 0)
    }

    func test_reset_cancelsAndAwaitsInFlightRun() async {
        let gate = SyncGate()
        let folders = StubFolderRepository()
        let service = self.makeService(folders: folders, epoch: SessionEpoch(), gate: gate)

        let run = Task { await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId) }
        await gate.reached()
        // The gate is never opened: only the cancellation lets the run end.
        await service.reset()

        let folderWrites = await folders.upsertCount
        XCTAssertEqual(folderWrites, 0)
        _ = await run.value
    }

    /// The semester run is an unstructured task shared by its callers. When
    /// the only caller is cancelled (the background watchdog), the run has
    /// to stop as well instead of pulling on unowned.
    func test_cancelledCaller_cancelsSharedRun() async {
        let gate = SyncGate()
        let folders = StubFolderRepository()
        let service = self.makeService(folders: folders, epoch: SessionEpoch(), gate: gate)

        let run = Task { await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId) }
        await gate.reached()
        run.cancel()
        await gate.cancelled()
        _ = await run.value

        let folderWrites = await folders.upsertCount
        XCTAssertEqual(folderWrites, 0)
    }

    // MARK: - Fixtures

    private func makeService(
        courses: CountingCourseRepository = CountingCourseRepository(),
        operations: StubSyncOperationRepository = StubSyncOperationRepository(),
        folders: StubFolderRepository = StubFolderRepository(),
        epoch: SessionEpoch = SessionEpoch(),
        gate: SyncGate? = nil
    ) -> FileRefSyncService {
        FileRefSyncService(
            clientProvider: { _ in
                await gate?.pass()
                return EmptyServer.makeClient()
            },
            courseRepository: courses,
            folderRepository: folders,
            fileRefRepository: StubFileRefRepository(),
            syncOperationRepository: operations,
            sessionEpoch: epoch
        )
    }
}

// MARK: - Stubs

/// Counts the semester-pull entry point. Holds one course of the semester
/// by default, so a run has something to pull.
private actor CountingCourseRepository: CourseRepository {
    private(set) var allCallCount = 0
    private let courses: [Course]

    init(courses: [Course] = [Course(id: "c-1", orgId: "dev", semesterId: "sem-1", title: "Course")]) {
        self.courses = courses
    }

    func upsert(_: Course) async throws {}
    func upsertAll(_: [Course]) async throws {}
    func find(id _: String, orgId _: String) async throws -> Course? {
        nil
    }

    func all(forOrgId _: String) async throws -> [Course] {
        self.allCallCount += 1
        return self.courses
    }

    func forSemester(_: String, orgId _: String) async throws -> [Course] {
        self.courses
    }

    func replaceAllForSemester(_: String, orgId _: String, with _: [Course]) async throws {}
    func updateColorGroup(_: Int, id _: String, orgId _: String) async throws {}
    func deleteAll(forOrgId _: String) async throws {}
}

private actor StubFolderRepository: FolderRepository {
    private(set) var upsertCount = 0

    func upsert(_: Folder) async throws {}
    func upsertAll(_: [Folder]) async throws {
        self.upsertCount += 1
    }

    func find(id _: String, orgId _: String) async throws -> Folder? {
        nil
    }

    func children(ofParent _: String, orgId _: String) async throws -> [Folder] {
        []
    }

    func roots(forRangeId _: String, orgId _: String) async throws -> [Folder] {
        []
    }

    func deleteAll(forOrgId _: String) async throws {}

    func pruneRange(_: String, orgId _: String, keepingIds _: Set<String>) async throws -> Set<String> {
        []
    }
}

private actor StubFileRefRepository: FileRefRepository {
    func upsert(_: FileRef) async throws {}
    func upsertAll(_: [FileRef]) async throws {}
    func find(id _: String, orgId _: String) async throws -> FileRef? {
        nil
    }

    func forFolder(_: String, orgId _: String) async throws -> [FileRef] {
        []
    }

    func markOpened(id _: String, orgId _: String) async throws {}
    func recentlyOpened(orgId _: String, limit _: Int) async throws -> [FileRef] {
        []
    }

    func recentlyProvided(orgId _: String, limit _: Int) async throws -> [FileRef] {
        []
    }

    func uploadedByMe(userId _: String, orgId _: String, limit _: Int) async throws -> [FileRef] {
        []
    }

    func personalFiles(userId _: String, orgId _: String, limit _: Int) async throws -> [FileRef] {
        []
    }

    func deleteAll(forOrgId _: String) async throws {}
    func pruneFolder(_: String, orgId _: String, keepingIds _: Set<String>) async throws {}
}

private actor StubSyncOperationRepository: SyncOperationRepository {
    private var stored: [SyncOperation] = []
    private(set) var upsertCount = 0

    func find(orgId: String, resource: SyncResource) async throws -> SyncOperation? {
        self.stored.first { $0.orgId == orgId && $0.resource == resource }
    }

    func all(forOrgId orgId: String) async throws -> [SyncOperation] {
        self.stored.filter { $0.orgId == orgId }
    }

    func upsert(_ operation: SyncOperation) async throws {
        self.upsertCount += 1
        self.stored.removeAll { $0.orgId == operation.orgId && $0.resource == operation.resource }
        self.stored.append(operation)
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.stored.removeAll { $0.orgId == orgId }
    }
}
