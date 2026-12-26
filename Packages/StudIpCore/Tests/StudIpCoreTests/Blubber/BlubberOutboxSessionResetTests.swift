//
//  BlubberOutboxSessionResetTests.swift
//  StudIpCoreTests / Blubber
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The outbox drain is the one sync that talks back to the server: a drain
//  still running at logout would post the previous account's queued message
//  and write its row after the tenant wipe. Each test holds the drain at a
//  `SyncGate` right before the request, signs out and only then lets go.
//

@testable import StudIpCore
import XCTest

final class BlubberOutboxSessionResetTests: StudIpTestCase {
    private typealias F = BlubberFixtures

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
        MockURLProtocol.handler = { request in
            (MockURLProtocol.jsonApiResponse(url: request.url!, status: 500), Data())
        }
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    private func makeWorker(
        gate: SyncGate,
        epoch: SessionEpoch,
        outbox: InMemoryBlubberOutboxRepository
    ) -> BlubberOutboxWorker {
        BlubberOutboxWorker(
            clientProvider: { _ in
                await gate.pass()
                return EmptyServer.makeClient()
            },
            outboxRepository: outbox,
            commentRepository: InMemoryBlubberCommentRepository(),
            now: { F.now },
            jitter: { 0.5 },
            sessionEpoch: epoch
        )
    }

    func test_reset_cancelsAndAwaitsRunningDrain_andNothingIsSent() async throws {
        let epoch = SessionEpoch()
        let gate = SyncGate()
        let outbox = InMemoryBlubberOutboxRepository()
        let worker = self.makeWorker(gate: gate, epoch: epoch, outbox: outbox)
        _ = try await worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "Hallo")

        let drain = Task { await worker.drain(orgId: F.orgId) }
        await gate.reached()
        // Logout: the epoch advances, then the sync services are reset.
        epoch.advance()
        // The gate is never opened: `reset()` can only return because it
        // cancelled the drain and waited for it to unwind.
        await worker.reset()

        let cancelled = await gate.observedCancellation
        XCTAssertTrue(cancelled, "reset must cancel the running drain")
        XCTAssertTrue(MockURLProtocol.recordedRequests.isEmpty, "no message may go out after the logout")
        let items = try await outbox.all(forOrgId: F.orgId)
        XCTAssertEqual(items.map(\.state), [.sending], "a stale drain writes nothing – the wipe removes the row")
        await drain.value
    }

    /// The reset is bounded at logout; a drain that outlives it must still
    /// find its epoch stale and neither send nor write.
    func test_drainReleasedAfterLogout_sendsAndWritesNothing() async throws {
        let epoch = SessionEpoch()
        let gate = SyncGate()
        let outbox = InMemoryBlubberOutboxRepository()
        let worker = self.makeWorker(gate: gate, epoch: epoch, outbox: outbox)
        _ = try await worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "Hallo")

        let drain = Task { await worker.drain(orgId: F.orgId) }
        await gate.reached()
        epoch.advance()
        await gate.open()
        await drain.value

        XCTAssertTrue(MockURLProtocol.recordedRequests.isEmpty)
        let items = try await outbox.all(forOrgId: F.orgId)
        XCTAssertEqual(items.map(\.state), [.sending], "no retry schedule written for the previous session")
    }

    /// The app shell outlives the start of a logout; its call then names the
    /// session that ended.
    func test_drainForAnEndedSession_sendsAndWritesNothing() async throws {
        let epoch = SessionEpoch()
        let gate = SyncGate()
        await gate.open()
        let outbox = InMemoryBlubberOutboxRepository()
        let worker = self.makeWorker(gate: gate, epoch: epoch, outbox: outbox)
        let session = epoch.current
        let item = try await worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "Hallo")

        epoch.advance()
        await worker.drain(orgId: F.orgId, session: session)

        XCTAssertTrue(MockURLProtocol.recordedRequests.isEmpty)
        let items = try await outbox.all(forOrgId: F.orgId)
        XCTAssertEqual(items, [item])
    }

    /// Baseline: without a logout the same drain does reach the server, so
    /// the tests above fail for the right reason.
    func test_drainInCurrentSession_sends() async throws {
        let epoch = SessionEpoch()
        let gate = SyncGate()
        await gate.open()
        let outbox = InMemoryBlubberOutboxRepository()
        let worker = self.makeWorker(gate: gate, epoch: epoch, outbox: outbox)
        _ = try await worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "Hallo")

        await worker.drain(orgId: F.orgId)

        XCTAssertEqual(MockURLProtocol.recordedRequests.map(\.httpMethod), ["POST"])
        let items = try await outbox.all(forOrgId: F.orgId)
        XCTAssertEqual(items.first?.attempt, 1, "the 500 schedules a retry")
    }

    /// After the reset the next session's drain runs normally – the reset
    /// must not leave the org marked as draining.
    func test_drainAfterReset_runsForTheNextSession() async throws {
        let epoch = SessionEpoch()
        let gate = SyncGate()
        let outbox = InMemoryBlubberOutboxRepository()
        let worker = self.makeWorker(gate: gate, epoch: epoch, outbox: outbox)
        _ = try await worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "Hallo")
        let drain = Task { await worker.drain(orgId: F.orgId) }
        await gate.reached()
        epoch.advance()
        await worker.reset()
        await drain.value

        // Next account: the wipe emptied the outbox, a new message is queued.
        try await outbox.deleteAll(forOrgId: F.orgId)
        await gate.open()
        _ = try await worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "Neu")
        await worker.drain(orgId: F.orgId)

        XCTAssertEqual(MockURLProtocol.recordedRequests.map(\.httpMethod), ["POST"])
    }
}
