//
//  SyncSessionEpochTests.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A sync that is in the air while the user signs out must not write the
//  previous account's rows back after the tenant wipe, and a re-login
//  within the cooldown must not be served the previous account's cached
//  result. Each test holds the run at a `SyncGate`, signs out (advances the
//  epoch, resets the service) and only then lets the run finish.
//

@testable import StudIpCore
import XCTest

final class SyncSessionEpochTests: StudIpTestCase {
    private static let orgId = "dev"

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

    // MARK: - Messages

    func test_messages_logoutDuringSync_persistsNothing() async {
        let epoch = SessionEpoch()
        let gate = SyncGate()
        let repo = WriteCountingMessageRepository()
        let service = MessageSyncService(
            clientProvider: { _ in await gate.pass(); return EmptyServer.makeClient() },
            repository: repo,
            sessionEpoch: epoch
        )

        let run = Task { await service.syncAggregated(orgId: Self.orgId) }
        await gate.reached()
        epoch.advance()
        await gate.open()
        let result = await run.value

        let writes = await repo.writeCount
        XCTAssertEqual(writes, 0, "a run started before the logout must not write")
        XCTAssertNil(result.currentUserId, "a stale run must not hand out the previous user id")
    }

    func test_messages_resetCancelsAndAwaitsInFlightRun() async {
        let epoch = SessionEpoch()
        let gate = SyncGate()
        let repo = WriteCountingMessageRepository()
        let service = MessageSyncService(
            clientProvider: { _ in await gate.pass(); return EmptyServer.makeClient() },
            repository: repo,
            sessionEpoch: epoch
        )

        let run = Task { await service.syncAggregated(orgId: Self.orgId) }
        await gate.reached()
        epoch.advance()
        // The gate is never opened: `reset()` can only return because it
        // cancelled the run and waited for it to unwind.
        await service.reset()

        let cancelled = await gate.observedCancellation
        XCTAssertTrue(cancelled, "reset must cancel the in-flight run")
        let writes = await repo.writeCount
        XCTAssertEqual(writes, 0)
        let result = await run.value
        XCTAssertNil(result.currentUserId)
    }

    func test_messages_reloginWithinCooldown_doesNotReturnPreviousUser() async {
        let epoch = SessionEpoch()
        let service = MessageSyncService(
            clientProvider: { _ in EmptyServer.makeClient() },
            repository: WriteCountingMessageRepository(),
            now: { Date(timeIntervalSince1970: 1_000_000) },
            sessionEpoch: epoch
        )
        let first = await service.syncAggregated(orgId: Self.orgId)
        XCTAssertEqual(first.currentUserId, "u-1")

        // Logout, then the next account of the same org signs in – within
        // the 60 s cooldown, the frozen clock makes that explicit.
        epoch.advance()
        await service.reset()
        EmptyServer.userId = "u-2"
        let second = await service.syncAggregated(orgId: Self.orgId)

        XCTAssertEqual(second.currentUserId, "u-2")
    }

    // MARK: - Events

    func test_events_logoutDuringSync_persistsNothing() async {
        let epoch = SessionEpoch()
        let gate = SyncGate()
        let repo = WriteCountingEventRepository()
        let service = EventSyncService(
            clientProvider: { _ in await gate.pass(); return EmptyServer.makeClient() },
            repository: repo,
            sessionEpoch: epoch
        )

        let aggregated = Task { await service.syncAggregated(orgId: Self.orgId) }
        let userFeed = Task { await service.syncUserFeedOnly(orgId: Self.orgId) }
        // Both runs must hold the old session when it ends; a run that only
        // starts afterwards belongs to the new session and may write.
        await gate.reached(count: 2)
        epoch.advance()
        await gate.open()
        await aggregated.value
        await userFeed.value

        let writes = await repo.writeCount
        XCTAssertEqual(writes, 0)
    }

    /// Tells an empty calendar from one that could not be read: refused
    /// events (403) are an answer, a server error is not.
    func test_events_lastRunFailed_followsTheServer() async {
        let service = EventSyncService(
            clientProvider: { _ in EmptyServer.makeClient() },
            repository: WriteCountingEventRepository(),
            sessionEpoch: SessionEpoch()
        )
        EmptyServer.install(status: 500)
        await service.syncAggregated(orgId: Self.orgId)
        let afterError = await service.lastRunFailed(orgId: Self.orgId)
        XCTAssertTrue(afterError)

        MockURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            guard path.hasSuffix("/courses/c-1/events") else {
                guard path.hasSuffix("/courses") else { return try EmptyServer.route(request) }
                return (
                    MockURLProtocol.jsonApiResponse(url: request.url!, status: 200),
                    Data(#"{"data":[{"type":"courses","id":"c-1","attributes":{"title":"A"}}]}"#.utf8)
                )
            }
            return (
                MockURLProtocol.jsonApiResponse(url: request.url!, status: 403),
                Data(#"{"errors":[{"status":"403"}]}"#.utf8)
            )
        }
        await service.syncAggregated(orgId: Self.orgId)
        let afterRefusal = await service.lastRunFailed(orgId: Self.orgId)
        XCTAssertFalse(afterRefusal)
        let syncedAt = await service.lastSuccessfulSync(orgId: Self.orgId)
        XCTAssertNil(syncedAt, "a refused course still keeps the run from counting as complete")
    }

    func test_messages_result_saysWhetherTheMailboxWasRead() async {
        let service = MessageSyncService(
            clientProvider: { _ in EmptyServer.makeClient() },
            repository: WriteCountingMessageRepository(),
            sessionEpoch: SessionEpoch()
        )
        EmptyServer.install(status: 500)
        let failed = await service.syncAggregated(orgId: Self.orgId)
        XCTAssertTrue(failed.failed)

        EmptyServer.install()
        let read = await service.syncAggregated(orgId: Self.orgId)
        XCTAssertFalse(read.failed)
    }

    func test_events_resetClearsCooldown() async {
        let epoch = SessionEpoch()
        let repo = WriteCountingEventRepository()
        let service = EventSyncService(
            clientProvider: { _ in EmptyServer.makeClient() },
            repository: repo,
            now: { Date(timeIntervalSince1970: 1_000_000) },
            sessionEpoch: epoch
        )
        await service.syncAggregated(orgId: Self.orgId)
        await service.syncAggregated(orgId: Self.orgId)
        let beforeLogout = await repo.writeCount
        XCTAssertEqual(beforeLogout, 1, "the second call falls into the cooldown")

        epoch.advance()
        await service.reset()
        await service.syncAggregated(orgId: Self.orgId)

        let afterRelogin = await repo.writeCount
        XCTAssertEqual(afterRelogin, 2, "the next account must get its own pull")
    }

    // MARK: - Announcements

    func test_announcements_logoutDuringSync_persistsNothing() async {
        let epoch = SessionEpoch()
        let gate = SyncGate()
        let repo = WriteCountingAnnouncementRepository()
        let service = AnnouncementSyncService(
            clientProvider: { _ in await gate.pass(); return EmptyServer.makeClient() },
            repository: repo,
            sessionEpoch: epoch
        )

        let aggregated = Task { await service.syncAggregated(orgId: Self.orgId) }
        let userFeed = Task { await service.syncUserFeedOnly(orgId: Self.orgId) }
        // Both runs must hold the old session when it ends; a run that only
        // starts afterwards belongs to the new session and may write.
        await gate.reached(count: 2)
        epoch.advance()
        await gate.open()
        await aggregated.value
        await userFeed.value

        let writes = await repo.writeCount
        XCTAssertEqual(writes, 0)
    }
}

// MARK: - Write-counting repositories

private actor WriteCountingMessageRepository: MessageRepository {
    private(set) var writeCount = 0

    func upsert(_: Message) async throws {
        self.writeCount += 1
    }

    func upsertAll(_: [Message]) async throws {
        self.writeCount += 1
    }

    func reconcileAll(_: [Message], orgId _: String) async throws {
        self.writeCount += 1
    }

    func find(id _: String, orgId _: String) async throws -> Message? {
        nil
    }

    func all(forOrgId _: String) async throws -> [Message] {
        []
    }

    func setRead(_: Bool, forId _: String, orgId _: String) async throws {}
    func deleteAll(forOrgId _: String) async throws {}
}

private actor WriteCountingEventRepository: EventRepository {
    private(set) var writeCount = 0

    func upsert(_: Event) async throws {
        self.writeCount += 1
    }

    func upsertAll(_: [Event]) async throws {
        self.writeCount += 1
    }

    func reconcileAll(_: [Event], orgId _: String) async throws {
        self.writeCount += 1
    }

    func find(id _: String, orgId _: String) async throws -> Event? {
        nil
    }

    func all(forOrgId _: String) async throws -> [Event] {
        []
    }

    func inRange(_: ClosedRange<Date>, orgId _: String) async throws -> [Event] {
        []
    }

    func forCourse(_: String, orgId _: String) async throws -> [Event] {
        []
    }

    func deleteAll(forOrgId _: String) async throws {}
}

private actor WriteCountingAnnouncementRepository: AnnouncementRepository {
    private(set) var writeCount = 0

    func upsert(_: Announcement) async throws {
        self.writeCount += 1
    }

    func upsertAll(_: [Announcement]) async throws {
        self.writeCount += 1
    }

    func reconcileAll(_: [Announcement], orgId _: String) async throws {
        self.writeCount += 1
    }

    func find(id _: String, orgId _: String) async throws -> Announcement? {
        nil
    }

    func all(forOrgId _: String) async throws -> [Announcement] {
        []
    }

    func forSeminar(_: String, orgId _: String) async throws -> [Announcement] {
        []
    }

    func delete(id _: String, orgId _: String) async throws {
        self.writeCount += 1
    }

    func deleteAll(forOrgId _: String) async throws {}
}
