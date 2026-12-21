//
//  TransportFaultMatrixTests.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Every sync service and the Blubber outbox under every transport fault:
//  offline, timeout, dropped connection, TLS failure, HTML error pages,
//  empty and truncated bodies, a 429 with an absurd `Retry-After` and a 401.
//  The single-service tests model the happy path and a well-formed
//  `JsonApiError`; these assert the invariant that has to hold whatever the
//  server does – see `FaultMatrix` in `SyncTestSupport.swift`.
//

@testable import StudIpCore
import XCTest

final class TransportFaultMatrixTests: StudIpTestCase {
    private static let orgId = "fault-org"
    private static let seededAt = Date(timeIntervalSince1970: 1_780_000_000)
    private static let now = Date(timeIntervalSince1970: 1_780_086_400)

    override func tearDown() async throws {
        MockURLProtocol.reset()
        EmptyServer.userId = "u-1"
        try await super.tearDown()
    }

    // MARK: - Messages

    func test_messageSync_survivesEveryFault() async throws {
        try await FaultMatrix.assertSurvivesEveryFault {
            let vault = FaultTokenVault()
            let client = vault.makeClient()
            let repo = FaultMessageRepository()
            try await repo.upsertAll([
                Message(
                    id: "m-1", orgId: Self.orgId, subject: "Klausur", bodyHtml: "", bodyPlain: "",
                    isRead: false, mkdate: Self.seededAt, chdate: Self.seededAt
                ),
                Message(
                    id: "m-2", orgId: Self.orgId, subject: "Raum", bodyHtml: "", bodyPlain: "",
                    isRead: true, mkdate: Self.seededAt, chdate: Self.seededAt
                )
            ])
            let operations = try await Self.seededOperations(.messages)
            let service = MessageSyncService(
                clientProvider: { _ in client },
                repository: repo,
                syncOperationRepository: operations,
                now: { Self.now },
                sessionEpoch: SessionEpoch()
            )
            return FaultCase(
                operation: {
                    let result = await service.syncAggregated(orgId: Self.orgId, force: true)
                    XCTAssertEqual(result.messageCount, 0)
                },
                store: { await repo.fingerprint + Self.fingerprint(operations) },
                vault: vault,
                orgId: Self.orgId
            )
        }
    }

    // MARK: - Events

    func test_eventSync_survivesEveryFault() async throws {
        try await FaultMatrix.assertSurvivesEveryFault {
            let (service, store, vault) = try await self.makeEventService()
            return FaultCase(
                operation: { await service.syncAggregated(orgId: Self.orgId, force: true) },
                store: store, vault: vault, orgId: Self.orgId
            )
        }
    }

    func test_eventUserFeedSync_survivesEveryFault() async throws {
        try await FaultMatrix.assertSurvivesEveryFault {
            let (service, store, vault) = try await self.makeEventService()
            return FaultCase(
                operation: { await service.syncUserFeedOnly(orgId: Self.orgId, force: true) },
                store: store, vault: vault, orgId: Self.orgId
            )
        }
    }

    func test_eventSingleCourseSync_survivesEveryFault() async throws {
        try await FaultMatrix.assertSurvivesEveryFault {
            let (service, store, vault) = try await self.makeEventService()
            return FaultCase(
                operation: { try await service.syncSingleCourse(courseId: "c-1", orgId: Self.orgId) },
                store: store, vault: vault, orgId: Self.orgId
            )
        }
    }

    private func makeEventService() async throws -> (EventSyncService, @Sendable () async -> String, FaultTokenVault) {
        let vault = FaultTokenVault()
        let client = vault.makeClient()
        let repo = FaultEventRepository()
        try await repo.upsertAll([
            Event(
                id: "e-1", orgId: Self.orgId, courseId: "c-1", title: "Vorlesung",
                start: Self.now, end: Self.now.addingTimeInterval(5_400), mkdate: Self.seededAt, chdate: Self.seededAt
            )
        ])
        let operations = try await Self.seededOperations(.events)
        let service = EventSyncService(
            clientProvider: { _ in client },
            repository: repo,
            syncOperationRepository: operations,
            now: { Self.now },
            sessionEpoch: SessionEpoch()
        )
        return (service, { await repo.fingerprint + Self.fingerprint(operations) }, vault)
    }

    // MARK: - Announcements

    func test_announcementSync_survivesEveryFault() async throws {
        try await FaultMatrix.assertSurvivesEveryFault {
            let (service, store, vault) = try await self.makeAnnouncementService()
            return FaultCase(
                operation: { await service.syncAggregated(orgId: Self.orgId, force: true) },
                store: store, vault: vault, orgId: Self.orgId
            )
        }
    }

    func test_announcementUserFeedSync_survivesEveryFault() async throws {
        try await FaultMatrix.assertSurvivesEveryFault {
            let (service, store, vault) = try await self.makeAnnouncementService()
            return FaultCase(
                operation: { await service.syncUserFeedOnly(orgId: Self.orgId, force: true) },
                store: store, vault: vault, orgId: Self.orgId
            )
        }
    }

    func test_announcementSingleCourseSync_survivesEveryFault() async throws {
        try await FaultMatrix.assertSurvivesEveryFault {
            let (service, store, vault) = try await self.makeAnnouncementService()
            return FaultCase(
                operation: { try await service.syncSingleCourse(seminarId: "c-1", orgId: Self.orgId) },
                store: store, vault: vault, orgId: Self.orgId
            )
        }
    }

    private func makeAnnouncementService() async throws
        -> (AnnouncementSyncService, @Sendable () async -> String, FaultTokenVault) {
        let vault = FaultTokenVault()
        let client = vault.makeClient()
        let repo = FaultAnnouncementRepository()
        try await repo.upsertAll([
            Announcement(
                id: "n-1", orgId: Self.orgId, seminarId: "c-1", topic: "Ausfall", bodyHtml: "", bodyPlain: "",
                mkdate: Self.seededAt, chdate: Self.seededAt
            ),
            Announcement(
                id: "n-2", orgId: Self.orgId, topic: "Wartung", bodyHtml: "", bodyPlain: "",
                mkdate: Self.seededAt, chdate: Self.seededAt
            )
        ])
        let operations = try await Self.seededOperations(.news)
        let service = AnnouncementSyncService(
            clientProvider: { _ in client },
            repository: repo,
            syncOperationRepository: operations,
            now: { Self.now },
            sessionEpoch: SessionEpoch()
        )
        return (service, { await repo.fingerprint + Self.fingerprint(operations) }, vault)
    }

    // MARK: - File refs

    func test_fileRefSemesterSync_survivesEveryFault() async throws {
        try await FaultMatrix.assertSurvivesEveryFault {
            let (service, store, vault) = try await self.makeFileRefService()
            return FaultCase(
                operation: {
                    let diff = await service.syncSemester(orgId: Self.orgId, semesterId: "sem-1", force: true)
                    XCTAssertTrue(diff.removedFileRefIds.isEmpty, "a fault reported files as deleted")
                },
                store: store, vault: vault, orgId: Self.orgId
            )
        }
    }

    func test_fileRefCourseSync_survivesEveryFault() async throws {
        try await FaultMatrix.assertSurvivesEveryFault {
            let (service, store, vault) = try await self.makeFileRefService()
            return FaultCase(
                operation: { await service.syncCourse(orgId: Self.orgId, courseId: "c-1") },
                store: store, vault: vault, orgId: Self.orgId
            )
        }
    }

    private func makeFileRefService() async throws
        -> (FileRefSyncService, @Sendable () async -> String, FaultTokenVault) {
        let vault = FaultTokenVault()
        let client = vault.makeClient()
        let courses = FaultCourseRepository([
            Course(id: "c-1", orgId: Self.orgId, semesterId: "sem-1", title: "Analysis"),
            Course(id: "c-2", orgId: Self.orgId, semesterId: "sem-1", title: "Algebra")
        ])
        let folders = FaultFolderRepository()
        try await folders.upsertAll([
            Folder(
                id: "f-1", orgId: Self.orgId, rangeId: "c-1", rangeType: "course", folderType: "RootFolder",
                name: "Allgemein", mkdate: Self.seededAt, chdate: Self.seededAt
            )
        ])
        let fileRefs = FaultFileRefRepository()
        try await fileRefs.upsertAll([
            FileRef(
                id: "r-1", orgId: Self.orgId, folderId: "f-1", name: "Skript.pdf",
                mkdate: Self.seededAt, chdate: Self.seededAt
            )
        ])
        let operations = try await Self.seededOperations(.fileRefs)
        let service = FileRefSyncService(
            clientProvider: { _ in client },
            courseRepository: courses,
            folderRepository: folders,
            fileRefRepository: fileRefs,
            syncOperationRepository: operations,
            now: { Self.now },
            sessionEpoch: SessionEpoch()
        )
        let store: @Sendable () async -> String = {
            await courses.fingerprint + folders.fingerprint + fileRefs.fingerprint + Self.fingerprint(operations)
        }
        return (service, store, vault)
    }

    // MARK: - Semesters

    func test_semesterSync_survivesEveryFault() async throws {
        try await FaultMatrix.assertSurvivesEveryFault {
            let vault = FaultTokenVault()
            let client = vault.makeClient()
            let repo = FaultSemesterRepository()
            try await repo.upsert(Semester(
                id: "sem-1", orgId: Self.orgId, title: "WS 26/27",
                start: Self.seededAt, end: Self.now, startOfLectures: Self.seededAt, endOfLectures: Self.now,
                isCurrent: true
            ))
            let service = SemesterSyncService(
                clientProvider: { _ in client }, repository: repo, sessionEpoch: SessionEpoch()
            )
            return FaultCase(
                operation: {
                    let count = await service.sync(orgId: Self.orgId)
                    XCTAssertEqual(count, 0)
                },
                store: { await repo.fingerprint },
                vault: vault,
                orgId: Self.orgId
            )
        }
    }

    // MARK: - Blubber

    func test_blubberListSync_survivesEveryFault() async throws {
        for full in [true, false] {
            try await FaultMatrix.assertSurvivesEveryFault {
                let (service, store, vault) = try await self.makeBlubberService()
                return FaultCase(
                    operation: {
                        let outcome = await service.syncList(orgId: BlubberFixtures.orgId, full: full)
                        XCTAssertNotEqual(outcome, .unavailable)
                    },
                    store: store, vault: vault, orgId: BlubberFixtures.orgId
                )
            }
        }
    }

    func test_blubberChannelSync_survivesEveryFault() async throws {
        for trigger in [BlubberSyncTrigger.open, .poll, .loadOlder] {
            try await FaultMatrix.assertSurvivesEveryFault {
                let (service, store, vault) = try await self.makeBlubberService()
                return FaultCase(
                    operation: {
                        let outcome = await service.syncChannel(
                            threadId: BlubberFixtures.threadId, orgId: BlubberFixtures.orgId, trigger: trigger
                        )
                        XCTAssertNotEqual(outcome, .unavailable, "a fault removed the channel")
                    },
                    store: store, vault: vault, orgId: BlubberFixtures.orgId
                )
            }
        }
    }

    private func makeBlubberService() async throws
        -> (BlubberSyncService, @Sendable () async -> String, FaultTokenVault) {
        let vault = FaultTokenVault()
        let client = vault.makeClient()
        let threads = InMemoryBlubberThreadRepository()
        let comments = InMemoryBlubberCommentRepository()
        try await threads.upsertAll([Self.blubberThread()])
        try await comments.upsertAll(BlubberFixtures.series(3))
        var state = BlubberChannelSyncState()
        _ = BlubberChannelSyncEngine.plan(.open, state: &state)
        try await threads.setSyncState(state, forId: BlubberFixtures.threadId, orgId: BlubberFixtures.orgId)
        let service = BlubberSyncService(
            clientProvider: { _ in client },
            threadRepository: threads,
            commentRepository: comments,
            now: { BlubberFixtures.now },
            sessionEpoch: SessionEpoch()
        )
        return (service, { await Self.blubberFingerprint(threads: threads, comments: comments) }, vault)
    }

    func test_blubberOutboxDrain_survivesEveryFault() async throws {
        try await FaultMatrix.assertSurvivesEveryFault {
            let vault = FaultTokenVault()
            let client = vault.makeClient()
            let outbox = InMemoryBlubberOutboxRepository()
            let comments = InMemoryBlubberCommentRepository()
            try await comments.upsertAll(BlubberFixtures.series(2))
            // A fresh item and one a previous process left mid-flight.
            try await outbox.save(BlubberFixtures.outboxItem("local-1"))
            try await outbox.save(BlubberFixtures.outboxItem(
                "local-2", content: "Zweite", createdAt: BlubberFixtures.at(30), state: .sending
            ))
            let worker = BlubberOutboxWorker(
                clientProvider: { _ in client },
                outboxRepository: outbox,
                commentRepository: comments,
                now: { BlubberFixtures.now },
                jitter: { 0.5 },
                sessionEpoch: SessionEpoch()
            )
            return FaultCase(
                operation: { await worker.drain(orgId: BlubberFixtures.orgId) },
                store: { await String(describing: try? comments.all(
                    threadId: BlubberFixtures.threadId, orgId: BlubberFixtures.orgId
                )) },
                outbox: { await (try? outbox.all(forOrgId: BlubberFixtures.orgId)) ?? [] },
                vault: vault,
                orgId: BlubberFixtures.orgId
            )
        }
    }

    // MARK: - Helpers

    /// A delta watermark from yesterday, so the runs take the
    /// `updated_since` path where the service supports it.
    private static func seededOperations(_ resource: SyncResource) async throws -> InMemorySyncOperationRepository {
        let operations = InMemorySyncOperationRepository()
        try await operations.upsert(SyncOperation(
            orgId: self.orgId,
            resource: resource,
            lastSuccessAt: self.seededAt,
            lastAttemptAt: self.seededAt,
            filterUpdatedSince: self.seededAt,
            status: .idle,
            failureReason: nil,
            failureCount: 0
        ))
        return operations
    }

    private static func fingerprint(_ operations: InMemorySyncOperationRepository) async -> String {
        await String(describing: try? operations.all(forOrgId: self.orgId))
    }

    private static func blubberThread() -> BlubberThread {
        BlubberThread(
            id: BlubberFixtures.threadId, orgId: BlubberFixtures.orgId, contextType: .course, contextId: "c-1",
            name: "Analysis", bodyHtml: nil, isCommentable: true, isWritable: true, isFollowed: true,
            latestActivity: BlubberFixtures.at(60), mkdate: BlubberFixtures.at(3_600),
            chdate: BlubberFixtures.at(60), serverUnseenCount: 0, localVisitedAt: nil
        )
    }

    private static func blubberFingerprint(
        threads: InMemoryBlubberThreadRepository,
        comments: InMemoryBlubberCommentRepository
    ) async -> String {
        let org = BlubberFixtures.orgId
        let thread = BlubberFixtures.threadId
        let rows = await String(describing: try? threads.all(forOrgId: org))
        let state = await String(describing: try? threads.syncState(forId: thread, orgId: org))
        let stored = await String(describing: try? comments.all(threadId: thread, orgId: org))
        return [rows, state, stored].joined(separator: "\n")
    }
}
