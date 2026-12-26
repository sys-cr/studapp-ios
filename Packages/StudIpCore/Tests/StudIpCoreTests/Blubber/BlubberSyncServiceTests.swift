// BlubberSyncServiceTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// The service wires the IO-free engine to the JSON:API client and the
// repositories: request shapes, persistence effects, coalescing, and the
// per-course gate (403/404 removes the channel locally).

@testable import StudIpCore
import XCTest

final class BlubberSyncServiceTests: StudIpTestCase {
    private typealias F = BlubberFixtures
    private let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private let threadId = "568344f541a946665eb5981c8c408040"

    private var threads: InMemoryBlubberThreadRepository!
    private var comments: InMemoryBlubberCommentRepository!
    private var service: BlubberSyncService!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
        self.threads = InMemoryBlubberThreadRepository()
        self.comments = InMemoryBlubberCommentRepository()
        let base = self.baseURL
        self.service = BlubberSyncService(
            clientProvider: { _ in JsonApiClient(
                baseURL: base,
                tokenProvider: { "tok" },
                session: MockURLProtocol.makeSession()
            ) },
            threadRepository: self.threads,
            commentRepository: self.comments,
            now: { F.now }
        )
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - Channel

    func test_openChannel_fetchesTailWithSortAndSparseFieldsAndStoresComments() async throws {
        try self.serve("blubber-comments-tail")
        let result = await self.service.syncChannel(threadId: self.threadId, orgId: "demo", trigger: .open)

        XCTAssertEqual(result, .synced(fetched: 6))
        let query = try XCTUnwrap(MockURLProtocol.recordedRequests.first?.url?.query?.removingPercentEncoding)
        XCTAssertTrue(query.contains("sort=-mkdate"))
        XCTAssertTrue(query.contains("page[limit]=50"))
        XCTAssertTrue(query.contains("include=author"))
        XCTAssertTrue(query.contains("fields[blubber-comments]="))
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1, "a tail must never follow links.next")

        let stored = try await self.comments.all(threadId: self.threadId, orgId: "demo")
        XCTAssertEqual(stored.count, 6)
        XCTAssertEqual(stored.last?.authorName, "Alex Muster")
        let state = try await self.threads.syncState(forId: self.threadId, orgId: "demo")
        XCTAssertEqual(state?.historyExhausted, true)
        XCTAssertEqual(state?.ranges.ranges.count, 1)
    }

    func test_poll_sendsStrictDeltaWithOneSecondOverlap() async throws {
        try self.serve("blubber-comments-tail")
        _ = await self.service.syncChannel(threadId: self.threadId, orgId: "demo", trigger: .open)
        MockURLProtocol.reset()
        try self.serve("blubber-comments-empty")

        let result = await self.service.syncChannel(threadId: self.threadId, orgId: "demo", trigger: .poll)

        XCTAssertEqual(result, .synced(fetched: 0))
        let query = try XCTUnwrap(MockURLProtocol.recordedRequests.first?.url?.query?.removingPercentEncoding)
        XCTAssertTrue(query.contains("filter[since]=2026-09-18T14:01:06Z"), query)
        XCTAssertTrue(query.contains("sort=mkdate"))
        XCTAssertTrue(query.contains("page[limit]=200"))
    }

    func test_sortRejected_switchesToSinceInstallMode() async throws {
        let body = try self.fixture("blubber-comments-sort-400")
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!, status: 400), body) }
        let result = await self.service.syncChannel(threadId: self.threadId, orgId: "demo", trigger: .open)
        XCTAssertEqual(result, .synced(fetched: 0))
        let state = try await self.threads.syncState(forId: self.threadId, orgId: "demo")
        XCTAssertEqual(state?.sinceInstallAnchor, F.now)
        XCTAssertEqual(state?.historyExhausted, true)
    }

    /// A server that refuses to sort is not asked to again, and a refusal
    /// never moves the point the messages are read from.
    func test_sinceInstallMode_asksWithoutSortAndKeepsItsAnchor() async throws {
        let anchor = F.at(3_600)
        var state = BlubberChannelSyncState()
        state.sinceInstallAnchor = anchor
        try await self.threads.setSyncState(state, forId: self.threadId, orgId: "demo")
        try self.serve("blubber-comments-tail")

        let read = await self.service.syncChannel(threadId: self.threadId, orgId: "demo", trigger: .poll)

        XCTAssertEqual(read, .synced(fetched: 6))
        let query = try XCTUnwrap(MockURLProtocol.recordedRequests.first?.url?.query?.removingPercentEncoding)
        XCTAssertFalse(query.contains("sort="), query)
        XCTAssertTrue(query.contains("filter[since]="), query)

        let body = try self.fixture("blubber-comments-sort-400")
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!, status: 400), body) }
        let refused = await self.service.syncChannel(threadId: self.threadId, orgId: "demo", trigger: .poll)

        XCTAssertEqual(refused, .failed(status: 400))
        let after = try await self.threads.syncState(forId: self.threadId, orgId: "demo")
        XCTAssertEqual(after?.sinceInstallAnchor, anchor)
    }

    /// The answer was written before the message; its absence means nothing.
    func test_refresh_keepsAMessageStoredWhileItRuns() async throws {
        let gate = SyncGate()
        let service = self.gatedService(gate)
        EmptyServer.install()
        try await self.comments.upsertAll([self.rekey(F.comment("old", mkdate: F.at(600)))])

        let threadId = self.threadId
        let refresh = Task { await service.syncChannel(threadId: threadId, orgId: "demo", trigger: .open) }
        await gate.reached()
        try await self.comments.upsertAll([self.rekey(F.comment("sent", mkdate: F.at(5)))])
        await gate.open()
        _ = await refresh.value

        let stored = try await self.comments.all(threadId: self.threadId, orgId: "demo")
        XCTAssertEqual(stored.map(\.id), ["sent"])
    }

    /// Joining the poll would answer "done" without having loaded anything.
    func test_loadOlder_duringAPoll_runsAfterIt() async throws {
        let gate = SyncGate()
        let service = self.gatedService(gate)
        EmptyServer.install()
        var state = BlubberChannelSyncState()
        state.ranges.insert(BlubberRange(from: F.at(600), to: F.at(60)))
        try await self.threads.setSyncState(state, forId: self.threadId, orgId: "demo")

        let threadId = self.threadId
        let poll = Task { await service.syncChannel(threadId: threadId, orgId: "demo", trigger: .poll) }
        await gate.reached()
        let older = Task { await service.syncChannel(threadId: threadId, orgId: "demo", trigger: .loadOlder) }
        try await Task.sleep(for: .milliseconds(100))
        await gate.open()
        _ = await (poll.value, older.value)

        let queries = MockURLProtocol.recordedRequests.compactMap { $0.url?.query?.removingPercentEncoding }
        XCTAssertEqual(queries.count, 2)
        XCTAssertTrue(queries.last?.contains("filter[before]=") == true, "\(queries)")
    }

    private func gatedService(_ gate: SyncGate) -> BlubberSyncService {
        BlubberSyncService(
            clientProvider: { _ in EmptyServer.makeClient(passing: gate) },
            threadRepository: self.threads,
            commentRepository: self.comments,
            now: { F.now },
            sessionEpoch: SessionEpoch()
        )
    }

    func test_forbiddenChannel_isRemovedLocally() async throws {
        try await self.threads.upsertAll([self.thread(self.threadId)])
        try await self.comments.upsertAll([F.comment("c1", mkdate: F.at(60))].map { self.rekey($0) })
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 403),
                Data(#"{"errors":[{"status":"403","title":"Forbidden"}]}"#.utf8)
            )
        }
        let result = await self.service.syncChannel(threadId: self.threadId, orgId: "demo", trigger: .open)
        XCTAssertEqual(result, .unavailable)
        let remaining = try await self.threads.find(id: self.threadId, orgId: "demo")
        XCTAssertNil(remaining)
        let count = try await self.comments.count(threadId: self.threadId, orgId: "demo")
        XCTAssertEqual(count, 0)
    }

    func test_serverError_isReportedWithoutTouchingLocalState() async throws {
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!, status: 503), Data()) }
        let result = await self.service.syncChannel(threadId: self.threadId, orgId: "demo", trigger: .open)
        XCTAssertEqual(result, .failed(status: 503))
        let state = try await self.threads.syncState(forId: self.threadId, orgId: "demo")
        XCTAssertNil(state)
    }

    func test_concurrentSyncsOfOneChannel_coalesceIntoOneRequest() async throws {
        try self.serve("blubber-comments-tail")
        async let first = self.service.syncChannel(threadId: self.threadId, orgId: "demo", trigger: .open)
        async let second = self.service.syncChannel(threadId: self.threadId, orgId: "demo", trigger: .open)
        _ = await (first, second)
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1)
    }

    func test_markVisited_andUnreadCount_useTheLocalMarker() async throws {
        try await self.threads.upsertAll([self.thread(self.threadId)])
        try self.serve("blubber-comments-tail")
        _ = await self.service.syncChannel(threadId: self.threadId, orgId: "demo", trigger: .open)

        let before = await self.service.unreadCount(threadId: self.threadId, orgId: "demo", currentUserId: "nobody")
        XCTAssertEqual(before, 6)
        await self.service.markVisited(threadId: self.threadId, orgId: "demo")
        let after = await self.service.unreadCount(threadId: self.threadId, orgId: "demo", currentUserId: "nobody")
        XCTAssertEqual(after, 0)
        let marker = try await self.threads.find(id: self.threadId, orgId: "demo")?.localVisitedAt
        XCTAssertEqual(marker, Date(timeIntervalSince1970: 1_789_740_067))
    }

    /// A poll that is still running when the channel closes must not write
    /// back ranges that claim the history the retention just dropped.
    func test_closeChannel_duringAPoll_leavesNoGapInTheRanges() async throws {
        let gate = SyncGate()
        let service = BlubberSyncService(
            clientProvider: { _ in await gate.pass(); return EmptyServer.makeClient() },
            threadRepository: self.threads,
            commentRepository: self.comments,
            now: { F.now },
            sessionEpoch: SessionEpoch()
        )
        EmptyServer.install()
        try await self.threads.upsertAll([self.thread(self.threadId)])
        try await self.comments.upsertAll(F.series(80).map { self.rekey($0) })
        var state = BlubberChannelSyncState()
        state.ranges.insert(BlubberRange(from: F.at(80 * 60), to: F.at(60)))
        try await self.threads.setSyncState(state, forId: self.threadId, orgId: "demo")

        let threadId = self.threadId
        let poll = Task { await service.syncChannel(threadId: threadId, orgId: "demo", trigger: .poll) }
        await gate.reached()
        let close = Task { await service.closeChannel(threadId: threadId, orgId: "demo") }
        // Gives an unserialised close the time to finish ahead of the poll.
        try await Task.sleep(for: .milliseconds(100))
        await gate.open()
        _ = await poll.value
        await close.value

        let stored = try await self.comments.all(threadId: self.threadId, orgId: "demo")
        XCTAssertEqual(stored.count, BlubberChannelSyncEngine.windowLimit)
        let after = try await self.threads.syncState(forId: self.threadId, orgId: "demo")
        XCTAssertEqual(after?.ranges.oldest, stored.first?.mkdate)
    }

    func test_closeChannel_appliesRetention() async throws {
        try await self.threads.upsertAll([self.thread(self.threadId)])
        try await self.comments.upsertAll(F.series(80).map { self.rekey($0) })
        var state = BlubberChannelSyncState()
        state.ranges.insert(BlubberRange(from: F.at(80 * 60), to: F.at(60)))
        state.historyExhausted = true
        try await self.threads.setSyncState(state, forId: self.threadId, orgId: "demo")

        await self.service.closeChannel(threadId: self.threadId, orgId: "demo")

        let count = try await self.comments.count(threadId: self.threadId, orgId: "demo")
        XCTAssertEqual(count, BlubberChannelSyncEngine.windowLimit)
        let trimmed = try await self.threads.syncState(forId: self.threadId, orgId: "demo")
        XCTAssertEqual(trimmed?.historyExhausted, false)
    }

    func test_hasUnread_readsTheLocalStoreOnly() async throws {
        try await self.threads.upsertAll([self.thread(self.threadId)])
        MockURLProtocol.reset()
        let empty = await self.service.hasUnread(orgId: "demo", currentUserId: "nobody")
        XCTAssertFalse(empty)

        try await self.comments.upsertAll([F.comment("c1", mkdate: F.at(60))].map { self.rekey($0) })
        let unread = await self.service.hasUnread(orgId: "demo", currentUserId: "nobody")
        XCTAssertTrue(unread)
        XCTAssertTrue(MockURLProtocol.recordedRequests.isEmpty, "the marker must never trigger a request")

        await self.service.markVisited(threadId: self.threadId, orgId: "demo")
        let afterReading = await self.service.hasUnread(orgId: "demo", currentUserId: "nobody")
        XCTAssertFalse(afterReading)
    }

    func test_hasUnread_ignoresHiddenAuthors() async throws {
        try await self.threads.upsertAll([self.thread(self.threadId)])
        try await self.comments.upsertAll([F.comment("c1", mkdate: F.at(60))].map { self.rekey($0) })
        let unread = await self.service.hasUnread(orgId: "demo", currentUserId: F.me, hiddenAuthorIds: [F.other])
        XCTAssertFalse(unread)
        let count = await self.service.unreadCount(
            threadId: self.threadId, orgId: "demo", currentUserId: F.me, hiddenAuthorIds: [F.other]
        )
        XCTAssertEqual(count, 0)
    }

    func test_hasUnread_ignoresOwnMessages() async throws {
        try await self.threads.upsertAll([self.thread(self.threadId)])
        try await self.comments.upsertAll([F.comment("mine", mkdate: F.at(30), author: F.me)].map { self.rekey($0) })
        let unread = await self.service.hasUnread(orgId: "demo", currentUserId: F.me)
        XCTAssertFalse(unread)
    }

    // MARK: - List

    func test_syncList_full_reconcilesChannelsWithSparseFields() async throws {
        try await self.threads.upsertAll([self.thread("stale")])
        try self.serve("blubber-threads-collection")
        let result = await self.service.syncList(orgId: "demo", full: true)
        XCTAssertEqual(result, .synced(fetched: 5))
        let query = try XCTUnwrap(MockURLProtocol.recordedRequests.first?.url?.query?.removingPercentEncoding)
        XCTAssertTrue(query.contains("fields[blubber-threads]="))
        XCTAssertFalse(query.contains("include=comments"))
        let ids = try await self.threads.all(forOrgId: "demo").map(\.id)
        XCTAssertEqual(ids.count, 5)
        XCTAssertFalse(ids.contains("stale"))
    }

    func test_syncList_delta_filtersSinceNewestActivity() async throws {
        try self.serve("blubber-threads-collection")
        _ = await self.service.syncList(orgId: "demo", full: true)
        MockURLProtocol.reset()
        try self.serve("blubber-threads-empty")
        _ = await self.service.syncList(orgId: "demo", full: false)
        let query = try XCTUnwrap(MockURLProtocol.recordedRequests.first?.url?.query?.removingPercentEncoding)
        XCTAssertTrue(query.contains("filter[since]=2026-09-18T14:01:06Z"), query)
        let ids = try await self.threads.all(forOrgId: "demo").map(\.id)
        XCTAssertEqual(ids.count, 5, "a delta never deletes")
    }

    func test_syncList_keepsTheGlobalStreamThread() async throws {
        // `global` is the "Globaler Blubber" channel the web opens by default;
        // its comments are the public stream and it accepts comments.
        var json = try JSONSerialization
            .jsonObject(with: self.fixture("blubber-threads-collection")) as? [String: Any] ?? [:]
        var data = json["data"] as? [[String: Any]] ?? []
        data.append([
            "type": "blubber-threads", "id": "global",
            "attributes": [
                "name": "Globaler Blubber",
                "context-type": "public",
                "is-commentable": true,
                "latest-activity": "2026-09-19T14:12:24+02:00",
                "mkdate": "2020-06-09T17:44:00+02:00",
                "chdate": "2020-06-09T17:44:00+02:00"
            ]
        ])
        json["data"] = data
        json["links"] = [String: Any]()
        let body = try JSONSerialization.data(withJSONObject: json)
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!), body) }

        let result = await self.service.syncList(orgId: "demo", full: true)

        XCTAssertEqual(result, .synced(fetched: 6))
        let global = try await self.threads.find(id: "global", orgId: "demo")
        XCTAssertEqual(global?.contextType, .public)
        XCTAssertEqual(global?.isCommentable, true)
    }

    // MARK: - Helpers

    private func thread(_ id: String) -> BlubberThread {
        BlubberThread(
            id: id, orgId: "demo", contextType: .course, contextId: "course-1", name: "Kanal", bodyHtml: nil,
            isCommentable: true, isWritable: false, isFollowed: false, latestActivity: F.now, mkdate: F.now,
            chdate: F.now, serverUnseenCount: nil, localVisitedAt: nil
        )
    }

    private func rekey(_ comment: BlubberComment) -> BlubberComment {
        BlubberComment(
            id: comment.id, orgId: "demo", threadId: self.threadId, authorId: comment.authorId,
            authorName: comment.authorName, bodyHtml: comment.bodyHtml, bodyPlain: comment.bodyPlain,
            contentRaw: comment.contentRaw, isWritable: comment.isWritable, mkdate: comment.mkdate,
            chdate: comment.chdate
        )
    }

    /// Serves a fixture as the only page: the real capture carries a
    /// `links.next` that the mock would answer with the same page again.
    private func serve(_ fixtureName: String) throws {
        var json = try JSONSerialization.jsonObject(with: self.fixture(fixtureName)) as? [String: Any] ?? [:]
        if var links = json["links"] as? [String: Any] {
            links["next"] = nil
            json["links"] = links
        }
        let body = try JSONSerialization.data(withJSONObject: json)
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!), body) }
    }

    private func fixture(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            // A missing fixture is a broken test, not a reason to skip it: a skip
            // keeps the run green while the case it covers is never exercised.
            throw MissingFixture(name: name)
        }
        return try Data(contentsOf: url)
    }
}
