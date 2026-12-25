// BlubberConversationServiceTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Starting a private chat is three calls without a way to undo the first
// one, so a failed attempt must resume instead of creating a second
// empty thread. Participants, leaving and following are covered too.

@testable import StudIpCore
import XCTest

final class BlubberConversationServiceTests: StudIpTestCase {
    private typealias F = BlubberFixtures
    private let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private var threads: InMemoryBlubberThreadRepository!
    private var comments: InMemoryBlubberCommentRepository!
    private var service: BlubberConversationService!
    private var epoch: SessionEpoch!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
        self.threads = InMemoryBlubberThreadRepository()
        self.comments = InMemoryBlubberCommentRepository()
        self.epoch = SessionEpoch()
        let base = self.baseURL
        self.service = BlubberConversationService(
            clientProvider: { _ in JsonApiClient(
                baseURL: base,
                tokenProvider: { "tok" },
                session: MockURLProtocol.makeSession()
            ) },
            threadRepository: self.threads,
            commentRepository: self.comments,
            sessionEpoch: self.epoch
        )
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - Server doubles

    private static func thread(_ id: String, name: String = "Loretta Textor, ich") -> String {
        """
        {"data":{"type":"blubber-threads","id":"\(id)","attributes":{"name":"\(name)","context-type":"private",
        "is-commentable":true,"is-writable":true,"is-followed":true,
        "latest-activity":"2026-09-20T09:04:11+02:00","mkdate":"2026-09-20T09:00:00+02:00","chdate":"2026-09-20T09:00:00+02:00"}}}
        """
    }

    private static let comment = """
    {"data":{"type":"blubber-comments","id":"c-1","attributes":{"content":"Hallo","content-html":"<div class=\\"formatted-content\\">Hallo</div>",
    "is-writable":true,"mkdate":"2026-09-20T09:04:11+02:00","chdate":"2026-09-20T09:04:11+02:00"},
    "relationships":{"author":{"data":{"type":"users","id":"user-me"}},"thread":{"data":{"type":"blubber-threads","id":"t-1"}}}}}
    """

    /// Answers each call of the private-chat flow; `failAt` refuses one step.
    private func serveFlow(failAt failingStep: Int? = nil) {
        let counter = StepCounter()
        MockURLProtocol.handler = { req in
            let step = counter.next()
            let path = req.url?.path ?? ""
            if step == failingStep {
                return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 500), Data())
            }
            if req.httpMethod == "POST", path.hasSuffix("/relationships/mentions") {
                return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 204), Data())
            }
            if req.httpMethod == "POST", path.hasSuffix("/comments") {
                return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 201), Data(Self.comment.utf8))
            }
            return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 200), Data(Self.thread("t-1").utf8))
        }
    }

    private final class StepCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func next() -> Int {
            self.lock.lock()
            defer { self.lock.unlock() }
            self.value += 1
            return self.value
        }
    }

    private func draft() -> BlubberPrivateChatDraft {
        BlubberPrivateChatDraft(participantIds: ["user-1"], message: "Hallo")
    }

    // MARK: - Starting a chat

    func test_start_createsThread_invites_andPostsTheFirstMessage() async throws {
        self.serveFlow()
        let result = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)

        guard case let .created(thread) = result else { return XCTFail("expected a chat, got \(result)") }
        XCTAssertEqual(thread.id, "t-1")
        XCTAssertEqual(thread.contextType, .private)
        let methods = MockURLProtocol.recordedRequests
            .map { "\($0.httpMethod ?? "") \($0.url?.lastPathComponent ?? "")" }
        XCTAssertEqual(methods, ["POST blubber-threads", "POST mentions", "POST comments", "GET t-1"])
        let stored = try await self.comments.all(threadId: "t-1", orgId: F.orgId)
        XCTAssertEqual(stored.map(\.id), ["c-1"])
    }

    func test_start_failingInvite_keepsTheThreadForTheRetry() async throws {
        self.serveFlow(failAt: 2)
        let first = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)

        guard case let .incomplete(draft, status) = first else { return XCTFail("expected an unfinished draft") }
        XCTAssertEqual(status, 500)
        XCTAssertEqual(draft.threadId, "t-1")
        XCTAssertFalse(draft.invited)
        let empty = try await self.threads.all(forOrgId: F.orgId)
        XCTAssertTrue(empty.isEmpty, "a chat without its first message is not stored")

        MockURLProtocol.reset()
        self.serveFlow()
        let second = await self.service.startPrivateChat(draft, orgId: F.orgId)

        guard case .created = second else { return XCTFail("retry should finish the chat") }
        let methods = MockURLProtocol.recordedRequests.map(\.httpMethod)
        XCTAssertEqual(methods, ["POST", "POST", "GET"], "the retry must not create a second thread")
    }

    func test_start_failingFirstMessage_resumesAtThatStep() async {
        self.serveFlow(failAt: 3)
        let first = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)

        guard case let .incomplete(draft, _) = first else { return XCTFail("expected an unfinished draft") }
        XCTAssertEqual(draft.threadId, "t-1")
        XCTAssertTrue(draft.invited)

        MockURLProtocol.reset()
        self.serveFlow()
        let second = await self.service.startPrivateChat(draft, orgId: F.orgId)
        guard case .created = second else { return XCTFail("retry should finish the chat") }
        let paths = MockURLProtocol.recordedRequests.map { $0.url?.lastPathComponent ?? "" }
        XCTAssertEqual(paths, ["comments", "t-1"], "only the missing steps run again")
    }

    /// The message is out, only reading the chat back failed: the retry must
    /// not send it a second time.
    func test_start_failingAfterTheFirstMessage_doesNotPostItAgain() async throws {
        self.serveFlow(failAt: 4)
        let first = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)

        guard case let .incomplete(draft, _) = first else { return XCTFail("expected an unfinished draft") }
        XCTAssertEqual(draft.postedMessage?.id, "c-1")

        MockURLProtocol.reset()
        self.serveFlow()
        let second = await self.service.startPrivateChat(draft, orgId: F.orgId)

        guard case .created = second else { return XCTFail("retry should finish the chat") }
        XCTAssertEqual(MockURLProtocol.recordedRequests.map(\.httpMethod), ["GET"])
        let stored = try await self.comments.all(threadId: "t-1", orgId: F.orgId)
        XCTAssertEqual(stored.map(\.id), ["c-1"], "the first message is still stored")
    }

    func test_start_logoutDuringTheRequests_storesNothing() async throws {
        self.serveFlow()
        let flow = try XCTUnwrap(MockURLProtocol.handler)
        let epoch = try XCTUnwrap(self.epoch)
        MockURLProtocol.handler = { req in
            if req.httpMethod == "GET" { epoch.advance() }
            return try flow(req)
        }

        let result = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)

        guard case .incomplete = result else { return XCTFail("a stale chat must not open") }
        let threads = try await self.threads.all(forOrgId: F.orgId)
        XCTAssertTrue(threads.isEmpty)
        let comments = try await self.comments.all(threadId: "t-1", orgId: F.orgId)
        XCTAssertTrue(comments.isEmpty)
    }

    // MARK: - Participants and following

    func test_participants_readNamesFromTheIncludedUsers() async throws {
        let json = """
        {"data":{"type":"blubber-threads","id":"t-1","attributes":{"name":"Chat","context-type":"private",
        "mkdate":"2026-09-20T09:00:00+02:00","chdate":"2026-09-20T09:00:00+02:00"}},
        "included":[{"type":"users","id":"u-2","attributes":{"formatted-name":"Loretta Textor","username":"loretta"}},
        {"type":"users","id":"u-1","attributes":{"formatted-name":"Alfred Mitschke","username":"alfred"}}]}
        """
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!), Data(json.utf8)) }

        let people = try await self.service.participants(threadId: "t-1", orgId: F.orgId)

        XCTAssertEqual(people.map(\.formattedName), ["Alfred Mitschke", "Loretta Textor"])
        XCTAssertEqual(people.first?.username, "alfred")
    }

    func test_leave_removesOnlyTheOwnMembershipAndTheLocalRows() async throws {
        try await self.threads.upsertAll([BlubberThread(
            id: "t-1", orgId: F.orgId, contextType: .private, contextId: nil, name: "Chat", bodyHtml: nil,
            isCommentable: true, isWritable: true, isFollowed: true, latestActivity: F.now, mkdate: F.now,
            chdate: F.now, serverUnseenCount: nil, localVisitedAt: nil
        )])
        try await self.comments.upsertAll([F.comment("c1", mkdate: F.at(60))])
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!, status: 204), Data()) }

        try await self.service.leave(threadId: "t-1", orgId: F.orgId, userId: F.me)

        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertTrue(request.url?.path.hasSuffix("blubber-threads/t-1/relationships/mentions") == true)
        let remaining = try await self.threads.all(forOrgId: F.orgId)
        XCTAssertTrue(remaining.isEmpty)
    }

    func test_setFollowed_storesTheAnswerAndKeepsTheReadMarker() async throws {
        try await self.threads.upsertAll([BlubberThread(
            id: "t-1", orgId: F.orgId, contextType: .private, contextId: nil, name: "Chat", bodyHtml: nil,
            isCommentable: true, isWritable: true, isFollowed: false, latestActivity: F.now, mkdate: F.now,
            chdate: F.now, serverUnseenCount: nil, localVisitedAt: F.at(10)
        )])
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), Data(Self.thread("t-1").utf8))
        }

        let thread = try await self.service.setFollowed(true, threadId: "t-1", orgId: F.orgId)

        XCTAssertEqual(MockURLProtocol.recordedRequests.first?.httpMethod, "PATCH")
        XCTAssertTrue(thread.isFollowed)
        let stored = try await self.threads.find(id: "t-1", orgId: F.orgId)
        XCTAssertEqual(stored?.localVisitedAt, F.at(10), "following must not reset the read marker")
    }
}
