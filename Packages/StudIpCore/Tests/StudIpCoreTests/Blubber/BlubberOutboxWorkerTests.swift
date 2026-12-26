// BlubberOutboxWorkerTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Delivery of queued comments: success re-keys to the server comment,
// retryable failures back off, final failures stay, and a retry after a
// timeout first looks for the comment the server may already hold.

@testable import StudIpCore
import XCTest

actor InMemoryBlubberOutboxRepository: BlubberOutboxRepository {
    private var rows: [String: BlubberOutboxItem] = [:]
    func save(_ item: BlubberOutboxItem) async throws {
        self.rows["\(item.orgId)|\(item.id)"] = item
    }

    func all(forOrgId orgId: String) async throws -> [BlubberOutboxItem] {
        self.rows.values.filter { $0.orgId == orgId }.sorted { $0.createdAt < $1.createdAt }
    }

    func remove(id: String, orgId: String) async throws {
        self.rows["\(orgId)|\(id)"] = nil
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows = self.rows.filter { $0.value.orgId != orgId }
    }
}

final class BlubberOutboxWorkerTests: StudIpTestCase {
    private typealias F = BlubberFixtures
    private let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private var outbox: InMemoryBlubberOutboxRepository!
    private var comments: InMemoryBlubberCommentRepository!
    private var worker: BlubberOutboxWorker!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
        self.outbox = InMemoryBlubberOutboxRepository()
        self.comments = InMemoryBlubberCommentRepository()
        let base = self.baseURL
        self.worker = BlubberOutboxWorker(
            clientProvider: { _ in JsonApiClient(
                baseURL: base,
                tokenProvider: { "tok" },
                session: MockURLProtocol.makeSession()
            ) },
            outboxRepository: self.outbox,
            commentRepository: self.comments,
            now: { F.now },
            jitter: { 0.5 }
        )
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func serveCreated(found: Bool = false, date: String? = nil) {
        let headers = date.map { ["Date": $0] } ?? [:]
        let json = #"""
        {"data":{"type":"blubber-comments","id":"srv-1","attributes":{"content":"Hallo","content-html":"<div class=\"formatted-content\">Hallo</div>",
         "is-writable":true,"mkdate":"2026-09-19T12:00:00+02:00","chdate":"2026-09-19T12:00:00+02:00"},
         "relationships":{"author":{"data":{"type":"users","id":"user-me"}},"thread":{"data":{"type":"blubber-threads","id":"thread-1"}}}}}
        """#
        let known = found ? #"{"data":[\#(json.dropFirst(8).dropLast())]}"# : #"{"data":[]}"#
        MockURLProtocol.handler = { req in
            req.httpMethod == "GET"
                ? (MockURLProtocol.jsonApiResponse(url: req.url!, status: 200, headers: headers), Data(known.utf8))
                : (MockURLProtocol.jsonApiResponse(url: req.url!, status: 201), Data(json.utf8))
        }
    }

    /// A worker on a device whose clock is ahead of the server clock.
    private func workerWithFastClock(by seconds: TimeInterval) -> BlubberOutboxWorker {
        let base = self.baseURL
        let deviceNow: @Sendable () -> Date = { F.now.addingTimeInterval(seconds) }
        return BlubberOutboxWorker(
            clientProvider: { _ in JsonApiClient(
                baseURL: base,
                tokenProvider: { "tok" },
                session: MockURLProtocol.makeSession(),
                now: deviceNow
            ) },
            outboxRepository: self.outbox,
            commentRepository: self.comments,
            now: deviceNow,
            jitter: { 0.5 }
        )
    }

    /// The server stamps the message with its own clock, ten minutes before
    /// the time the device believes it was sent.
    func test_retry_withAFastDeviceClock_findsTheMessageOnTheServer() async throws {
        self.serveCreated(found: true, date: "Sat, 19 Sep 2026 10:00:00 GMT")
        self.worker = self.workerWithFastClock(by: 600)
        try await self.enqueueUnanswered()
        await self.worker.drain(orgId: F.orgId)

        XCTAssertEqual(MockURLProtocol.recordedRequests.map(\.httpMethod), ["GET"])
        let since = MockURLProtocol.recordedRequests.first?.url?.query?.removingPercentEncoding ?? ""
        XCTAssertTrue(since.contains("filter[since]=2026-09-18"), "the filter must include the message: \(since)")
        let remaining = try await self.outbox.all(forOrgId: F.orgId)
        XCTAssertTrue(remaining.isEmpty)
    }

    /// With a fast device clock an earlier message of the same text lies
    /// outside the device's own time window; it is still not the copy.
    func test_retry_withAFastDeviceClock_sendsASecondIdenticalMessage() async throws {
        self.serveCreated(found: true, date: "Sat, 19 Sep 2026 10:00:00 GMT")
        self.worker = self.workerWithFastClock(by: 600)
        try await self.comments.upsertAll([F.comment("srv-1", mkdate: F.now, author: F.me, body: "Hallo")])
        try await self.enqueueUnanswered()
        await self.worker.drain(orgId: F.orgId)

        XCTAssertEqual(MockURLProtocol.recordedRequests.map(\.httpMethod), ["GET", "POST"])
    }

    /// Queues "Hallo" as a message whose first attempt got no answer.
    private func enqueueUnanswered() async throws {
        var item = try await self.worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "Hallo")
        item.attempt = 1
        try await self.outbox.save(item)
    }

    /// The server took the message, only its answer was lost.
    func test_retry_findsTheMessageOnTheServer_andDoesNotPostAgain() async throws {
        self.serveCreated(found: true)
        try await self.enqueueUnanswered()
        await self.worker.drain(orgId: F.orgId)

        XCTAssertEqual(MockURLProtocol.recordedRequests.map(\.httpMethod), ["GET"])
        let remaining = try await self.outbox.all(forOrgId: F.orgId)
        XCTAssertTrue(remaining.isEmpty)
        let stored = try await self.comments.all(threadId: F.threadId, orgId: F.orgId)
        XCTAssertEqual(stored.map(\.id), ["srv-1"])
    }

    func test_retry_withoutAnAnswerFromTheServer_waits() async throws {
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!, status: 503), Data()) }
        try await self.enqueueUnanswered()
        await self.worker.drain(orgId: F.orgId)

        XCTAssertFalse(MockURLProtocol.recordedRequests.contains { $0.httpMethod == "POST" })
        let items = try await self.outbox.all(forOrgId: F.orgId)
        XCTAssertEqual(items.first?.attempt, 2)
    }

    func test_drain_postsAndReplacesTheItemWithTheServerComment() async throws {
        self.serveCreated()
        _ = try await self.worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "Hallo")
        await self.worker.drain(orgId: F.orgId)

        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertTrue(request.url?.path.hasSuffix("blubber-threads/\(F.threadId)/comments") == true)
        let remaining = try await self.outbox.all(forOrgId: F.orgId)
        XCTAssertTrue(remaining.isEmpty)
        let stored = try await self.comments.all(threadId: F.threadId, orgId: F.orgId)
        XCTAssertEqual(stored.map(\.id), ["srv-1"])
        XCTAssertEqual(stored.first?.bodyPlain, "Hallo")
    }

    func test_drain_serverError_schedulesRetryWithBackoff() async throws {
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!, status: 503), Data()) }
        _ = try await self.worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "Hallo")
        await self.worker.drain(orgId: F.orgId)
        let items = try await self.outbox.all(forOrgId: F.orgId)
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.attempt, 1)
        XCTAssertEqual(item.state, .pending(nextAttemptAt: F.now.addingTimeInterval(2)))
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1, "not due again within the same drain")
    }

    func test_drain_finalRejection_staysOnTheMessage() async throws {
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 403),
                Data(#"{"errors":[{"status":"403","title":"Forbidden"}]}"#.utf8)
            )
        }
        _ = try await self.worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "Hallo")
        await self.worker.drain(orgId: F.orgId)
        let items = try await self.outbox.all(forOrgId: F.orgId)
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.state, .failed(status: 403))
    }

    func test_retryAfterTimeout_findsTheDuplicateInsteadOfPostingAgain() async throws {
        var item = try await self.worker.enqueue(
            threadId: F.threadId,
            orgId: F.orgId,
            authorId: F.me,
            content: "Bis morgen!"
        )
        item.attempt = 1
        item.state = .pending(nextAttemptAt: F.now)
        try await self.outbox.save(item)
        try await self.comments.upsertAll([F.comment(
            "srv",
            mkdate: F.now.addingTimeInterval(30),
            author: F.me,
            body: "Bis morgen!"
        )])
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!, status: 500), Data()) }

        await self.worker.drain(orgId: F.orgId)

        XCTAssertTrue(MockURLProtocol.recordedRequests.isEmpty)
        let remaining = try await self.outbox.all(forOrgId: F.orgId)
        XCTAssertTrue(remaining.isEmpty)
    }

    /// A delivered message is not the copy of an identical second one whose
    /// first attempt failed: the retry must reach the server.
    func test_retryOfAnIdenticalMessage_queuedAfterTheFirstArrived_isSent() async throws {
        try await self.assertIdenticalSecondMessageIsSent(queuedBeforeDelivery: false)
    }

    func test_retryOfAnIdenticalMessage_queuedBeforeTheFirstArrived_isSent() async throws {
        try await self.assertIdenticalSecondMessageIsSent(queuedBeforeDelivery: true)
    }

    private func assertIdenticalSecondMessageIsSent(queuedBeforeDelivery: Bool) async throws {
        self.serveCreated()
        func enqueue() async throws -> BlubberOutboxItem {
            try await self.worker.enqueue(
                threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "Hallo"
            )
        }
        _ = try await enqueue()
        var second: BlubberOutboxItem
        if queuedBeforeDelivery {
            second = try await enqueue()
            second.state = .pending(nextAttemptAt: F.now.addingTimeInterval(60))
            try await self.outbox.save(second)
            await self.worker.drain(orgId: F.orgId)
            let queued = try await self.outbox.all(forOrgId: F.orgId)
            second = try XCTUnwrap(queued.first)
        } else {
            await self.worker.drain(orgId: F.orgId)
            second = try await enqueue()
        }
        // The first attempt of the second message failed.
        second.attempt = 1
        second.state = .pending(nextAttemptAt: F.now)
        try await self.outbox.save(second)
        // The server stamps the first message within the clock skew.
        try await self.comments.upsertAll([F.comment("srv-1", mkdate: F.now, author: F.me, body: "Hallo")])

        await self.worker.drain(orgId: F.orgId)

        XCTAssertEqual(MockURLProtocol.recordedRequests.map(\.httpMethod), ["POST", "GET", "POST"])
        let remaining = try await self.outbox.all(forOrgId: F.orgId)
        XCTAssertTrue(remaining.isEmpty)
    }

    func test_drain_recoversAnItemLeftInSending() async throws {
        // App killed mid-POST: an item left in `.sending` is sent again
        // and does not block its channel for good.
        self.serveCreated()
        var item = try await self.worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "Hallo")
        item.state = .sending
        try await self.outbox.save(item)

        await self.worker.drain(orgId: F.orgId)

        let remaining = try await self.outbox.all(forOrgId: F.orgId)
        XCTAssertTrue(remaining.isEmpty, "the interrupted item must be delivered on the next drain")
        XCTAssertEqual(MockURLProtocol.recordedRequests.map(\.httpMethod), ["GET", "POST"])
    }

    /// Someone gives up on a message while an attempt is running.
    func test_discardDuringAnAttemptWithoutAnswer_staysDiscarded() async throws {
        let item = try await self.worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "x")
        let worker = try XCTUnwrap(self.worker)
        MockURLProtocol.handler = { req in
            let discarded = DispatchSemaphore(value: 0)
            Task {
                try? await worker.discard(id: item.id, orgId: F.orgId)
                discarded.signal()
            }
            discarded.wait()
            return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 503), Data())
        }

        await self.worker.drain(orgId: F.orgId)

        let remaining = try await self.outbox.all(forOrgId: F.orgId)
        XCTAssertTrue(remaining.isEmpty)
    }

    func test_retryAndDiscard_changeTheItemState() async throws {
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 422),
                Data(#"{"errors":[{"status":"422","title":"Unprocessable"}]}"#.utf8)
            )
        }
        let item = try await self.worker.enqueue(threadId: F.threadId, orgId: F.orgId, authorId: F.me, content: "x")
        await self.worker.drain(orgId: F.orgId)
        try await self.worker.retry(id: item.id, orgId: F.orgId)
        let afterRetry = try await self.outbox.all(forOrgId: F.orgId)
        let retried = try XCTUnwrap(afterRetry.first)
        XCTAssertEqual(retried.state, .pending(nextAttemptAt: F.now))
        try await self.worker.discard(id: item.id, orgId: F.orgId)
        let remaining = try await self.outbox.all(forOrgId: F.orgId)
        XCTAssertTrue(remaining.isEmpty)
    }
}
