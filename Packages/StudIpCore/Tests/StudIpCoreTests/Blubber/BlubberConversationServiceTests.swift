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
    private var drafts: InMemoryBlubberDraftStore!
    private var service: BlubberConversationService!
    private var epoch: SessionEpoch!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
        self.threads = InMemoryBlubberThreadRepository()
        self.comments = InMemoryBlubberCommentRepository()
        self.drafts = InMemoryBlubberDraftStore()
        self.epoch = SessionEpoch()
        self.service = self.makeService()
    }

    /// Everything but the repositories starts anew, as after a restart.
    private func makeService(draftStore: (any BlubberDraftStore)? = nil) -> BlubberConversationService {
        let base = self.baseURL
        return BlubberConversationService(
            clientProvider: { _ in JsonApiClient(
                baseURL: base,
                tokenProvider: { "tok" },
                session: MockURLProtocol.makeSession()
            ) },
            threadRepository: self.threads,
            commentRepository: self.comments,
            draftStore: draftStore ?? self.drafts,
            sessionEpoch: self.epoch
        )
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - Server doubles

    private static func thread(_ id: String, name: String = "Lena Testfeld, ich") -> String {
        """
        {"data":{"type":"blubber-threads","id":"\(id)","attributes":{"name":"\(name)","context-type":"private",
        "is-commentable":true,"is-writable":true,"is-followed":true,
        "latest-activity":"2026-09-20T09:04:11+02:00","mkdate":"2026-09-20T09:00:00+02:00","chdate":"2026-09-20T09:00:00+02:00"}}}
        """
    }

    private static let commentResource = """
    {"type":"blubber-comments","id":"c-1","attributes":{"content":"Hallo","content-html":"<div class=\\"formatted-content\\">Hallo</div>",
    "is-writable":true,"mkdate":"2026-09-20T09:04:11+02:00","chdate":"2026-09-20T09:04:11+02:00"},
    "relationships":{"author":{"data":{"type":"users","id":"user-me"}},"thread":{"data":{"type":"blubber-threads","id":"t-1"}}}}
    """

    private static let comment = #"{"data":\#(commentResource)}"#

    private static let me = #"{"data":{"type":"users","id":"user-me","attributes":{"username":"me"}}}"#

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
            if path.hasSuffix("/comments") {
                return (MockURLProtocol.jsonApiResponse(url: req.url!), Data(#"{"data":[]}"#.utf8))
            }
            if path.hasSuffix("/users/me") {
                return (MockURLProtocol.jsonApiResponse(url: req.url!), Data(Self.me.utf8))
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
        let lena = UserSummary(id: "user-1", orgId: F.orgId, username: "lena", formattedName: "Lena Testfeld")
        return BlubberPrivateChatDraft(participants: [lena], message: "Hallo")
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
        XCTAssertEqual(draft.possiblyInvitedIds, ["user-1"], "the answer proves nothing")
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
        XCTAssertEqual(paths, ["me", "comments", "comments", "t-1"], "only the missing steps run again")
        XCTAssertEqual(
            MockURLProtocol.recordedRequests.map(\.httpMethod), ["GET", "GET", "POST", "GET"],
            "the message is looked for before it is sent again"
        )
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

    func test_start_logoutDuringTheRequests_doesNotStoreTheDraftAgain() async throws {
        self.serveFlow()
        let flow = try XCTUnwrap(MockURLProtocol.handler)
        let epoch = try XCTUnwrap(self.epoch)
        let drafts = try XCTUnwrap(self.drafts)
        MockURLProtocol.handler = { req in
            if req.url?.path.hasSuffix("/blubber-threads") == true {
                epoch.advance()
                drafts.save(nil, forOrgId: F.orgId)
            }
            return try flow(req)
        }

        _ = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)

        XCTAssertNil(self.drafts.load(forOrgId: F.orgId))
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1, "no invitation for a session that ended")
    }

    // MARK: - After a restart

    /// What the store held when the server got the request is what a restarted
    /// app knows; the answer never reached it.
    private func draftWhenQuit(at suffix: String) async throws -> BlubberPrivateChatDraft {
        let flow = try XCTUnwrap(MockURLProtocol.handler)
        let drafts = try XCTUnwrap(self.drafts)
        let atRequest = InMemoryBlubberDraftStore()
        MockURLProtocol.handler = { req in
            if req.httpMethod == "POST", req.url?.path.hasSuffix(suffix) == true {
                atRequest.save(drafts.load(forOrgId: F.orgId), forOrgId: F.orgId)
                throw URLError(.networkConnectionLost)
            }
            return try flow(req)
        }
        _ = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)
        return try XCTUnwrap(atRequest.load(forOrgId: F.orgId))
    }

    func test_restart_beforeTheCreateAnswer_continuesInTheCreatedChat() async throws {
        self.serveFlow()
        let left = try await self.draftWhenQuit(at: "/blubber-threads")
        self.drafts.save(left, forOrgId: F.orgId)
        try self.serve(listing: ListedChat())
        let restarted = self.makeService()

        let stored = await restarted.unfinishedChat(orgId: F.orgId)
        let result = try await restarted.startPrivateChat(XCTUnwrap(stored), orgId: F.orgId)

        guard case .created = result else { return XCTFail("retry should finish the chat") }
        XCTAssertEqual(self.posts(to: "/blubber-threads").count, 1, "no second chat")
        XCTAssertNil(self.drafts.load(forOrgId: F.orgId), "a finished chat is no draft any more")
    }

    func test_restart_beforeTheMessageAnswer_looksForTheMessageFirst() async throws {
        self.serveFlow()
        let left = try await self.draftWhenQuit(at: "/comments")

        XCTAssertEqual(left.threadId, "t-1")
        XCTAssertTrue(left.invited)
        XCTAssertTrue(left.messageAttempted)
        XCTAssertEqual(left.participants.map(\.formattedName), ["Lena Testfeld"])
    }

    /// A closed form does not end its attempt; one opened meanwhile must not
    /// continue from a state that is about to change.
    func test_unfinishedChat_waitsForARunningAttempt() async throws {
        self.serveFlow()
        let flow = try XCTUnwrap(MockURLProtocol.handler)
        let reached = self.expectation(description: "request sent")
        let release = DispatchSemaphore(value: 0)
        MockURLProtocol.handler = { req in
            if req.url?.path.hasSuffix("/blubber-threads") == true {
                reached.fulfill()
                release.wait()
            }
            return try flow(req)
        }
        let service = try XCTUnwrap(self.service)
        let draft = self.draft()
        let attempt = Task { await service.startPrivateChat(draft, orgId: F.orgId) }
        await self.fulfillment(of: [reached], timeout: 5)
        XCTAssertNotNil(self.drafts.load(forOrgId: F.orgId))

        async let unfinished = service.unfinishedChat(orgId: F.orgId)
        release.signal()

        let found = await unfinished
        XCTAssertNil(found, "the attempt finished the chat")
        _ = await attempt.value
    }

    func test_discard_forgetsTheChat() async {
        self.serveFlow(failAt: 2)
        _ = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)
        XCTAssertNotNil(self.drafts.load(forOrgId: F.orgId))

        await self.service.discardUnfinishedChat(orgId: F.orgId)

        XCTAssertNil(self.drafts.load(forOrgId: F.orgId))
    }

    /// Removing the chat from the home screen discards while an attempt runs.
    func test_discardDuringAnAttempt_storesNothingAndSendsNoFurtherStep() async throws {
        self.serveFlow()
        let flow = try XCTUnwrap(MockURLProtocol.handler)
        let reached = self.expectation(description: "request sent")
        let release = DispatchSemaphore(value: 0)
        MockURLProtocol.handler = { req in
            reached.fulfill()
            release.wait()
            return try flow(req)
        }
        let service = try XCTUnwrap(self.service)
        let draft = self.draft()
        let attempt = Task { await service.startPrivateChat(draft, orgId: F.orgId) }
        await self.fulfillment(of: [reached], timeout: 5)

        await service.discardUnfinishedChat(orgId: F.orgId)
        release.signal()
        _ = await attempt.value

        XCTAssertNil(self.drafts.load(forOrgId: F.orgId))
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1, "nobody is invited any more")
        let threads = try await self.threads.all(forOrgId: F.orgId)
        XCTAssertTrue(threads.isEmpty)

        MockURLProtocol.reset()
        self.serveFlow()
        let next = await service.startPrivateChat(draft, orgId: F.orgId)
        guard case .created = next else { return XCTFail("a new chat starts as usual") }
    }

    // MARK: - Lost answers

    /// A chat as the list returns it; the defaults describe the one an
    /// earlier attempt created. A real server names the current time as the
    /// latest activity of a chat without comments.
    private struct ListedChat {
        var author = F.me
        var content = "Hallo"
        var hasComment = false
        var participants = [F.me]

        var resource: String {
            """
            {"type":"blubber-threads","id":"t-lost","attributes":{"name":"ich","context-type":"private",
            "content":"\(self.content)","latest-activity":"2026-09-20T09:04:11+02:00",
            "mkdate":"2026-09-20T09:00:00+02:00","chdate":"2026-09-20T09:00:00+02:00"},
            "relationships":{"author":{"data":{"type":"users","id":"\(self.author)"}}}}
            """
        }

        var withParticipants: String {
            let users = self.participants.map { #"{"type":"users","id":"\#($0)","attributes":{}}"# }
            return #"{"data":\#(self.resource),"included":[\#(users.joined(separator: ","))]}"#
        }

        var comments: String {
            let resource = BlubberConversationServiceTests.commentResource
            return self.hasComment ? #"{"data":[\#(resource)]}"# : #"{"data":[]}"#
        }
    }

    /// The normal flow around a list with `chat`; requests in `lost` reach
    /// the server, but their answers do not come back.
    private func serve(listing chat: ListedChat, lost: String? = nil) throws {
        self.serveFlow()
        let flow = try XCTUnwrap(MockURLProtocol.handler)
        MockURLProtocol.handler = { req in
            let path = req.url?.path ?? ""
            if let lost, req.httpMethod == "POST", path.hasSuffix(lost) { throw URLError(.timedOut) }
            guard req.httpMethod == "GET" else { return try flow(req) }
            let isParticipantQuery = req.url?.query?.contains("include=mentions") == true
            let json: String? = switch true {
            case path.hasSuffix("/blubber-threads"): #"{"data":[\#(chat.resource)]}"#
            case path.hasSuffix("/t-lost/comments"): chat.comments
            case isParticipantQuery: chat.withParticipants
            default: nil
            }
            guard let json else { return try flow(req) }
            return (MockURLProtocol.jsonApiResponse(url: req.url!), Data(json.utf8))
        }
    }

    /// Two attempts; the server's answer to the first `lost` request is lost.
    private func startTwice(listing chat: ListedChat, lost: String) async throws -> BlubberConversationService
        .StartResult {
        try self.serve(listing: chat, lost: lost)
        let first = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)
        guard case let .incomplete(draft, _) = first else {
            XCTFail("expected an unfinished draft")
            return first
        }
        try self.serve(listing: chat)
        return await self.service.startPrivateChat(draft, orgId: F.orgId)
    }

    private func posts(to suffix: String) -> [String] {
        MockURLProtocol.recordedRequests
            .filter { $0.httpMethod == "POST" }
            .compactMap { $0.url?.path }
            .filter { $0.hasSuffix(suffix) }
    }

    func test_retry_afterALostCreateAnswer_continuesInTheCreatedChat() async throws {
        let result = try await self.startTwice(listing: ListedChat(), lost: "/blubber-threads")

        guard case .created = result else { return XCTFail("retry should finish the chat") }
        XCTAssertEqual(self.posts(to: "/blubber-threads").count, 1, "no second chat")
        XCTAssertTrue(self.posts(to: "/comments").first?.hasSuffix("blubber-threads/t-lost/comments") == true)
    }

    /// Inviting people into a chat with other content, history or members
    /// would show them what is not meant for them.
    func test_retry_neverContinuesInAChatThatCouldBeAnotherOne() async throws {
        let others = [
            ListedChat(author: F.other),
            ListedChat(content: "Etwas anderes"),
            ListedChat(hasComment: true),
            ListedChat(participants: [F.me, F.other]),
            ListedChat(participants: [])
        ]
        for chat in others {
            MockURLProtocol.reset()
            _ = try await self.startTwice(listing: chat, lost: "/blubber-threads")
            XCTAssertEqual(self.posts(to: "/blubber-threads").count, 2, "\(chat)")
        }
    }

    func test_retry_neverContinuesInAChatKnownBefore() async throws {
        try await self.threads.upsertAll([BlubberThread(
            id: "t-lost", orgId: F.orgId, contextType: .private, contextId: nil, name: "ich", bodyHtml: nil,
            isCommentable: true, isWritable: true, isFollowed: true, latestActivity: nil, mkdate: F.now,
            chdate: F.now, serverUnseenCount: nil, localVisitedAt: nil
        )])
        _ = try await self.startTwice(listing: ListedChat(), lost: "/blubber-threads")
        XCTAssertEqual(self.posts(to: "/blubber-threads").count, 2)
    }

    /// Whether the text may still change depends on whether the server can
    /// have the chat.
    func test_failedCreation_fixesTheTextOnlyWhenTheServerMayHaveTheChat() async {
        let outcomes: [(name: String, answer: Result<Int, URLError>, isFixed: Bool)] = [
            ("refused", .success(422), false),
            ("rate limit", .success(429), false),
            ("offline", .failure(URLError(.notConnectedToInternet)), false),
            ("request timeout", .success(408), true),
            ("server error", .success(500), true),
            ("no answer", .failure(URLError(.timedOut)), true),
            ("dropped", .failure(URLError(.networkConnectionLost)), true)
        ]
        for outcome in outcomes {
            self.drafts.save(nil, forOrgId: F.orgId)
            MockURLProtocol.handler = { req in
                try (MockURLProtocol.jsonApiResponse(url: req.url!, status: outcome.answer.get()), Data())
            }

            let result = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)

            guard case let .incomplete(draft, _) = result else { return XCTFail("expected an unfinished draft") }
            XCTAssertEqual(draft.knownThreadIds != nil, outcome.isFixed, outcome.name)
            XCTAssertEqual(self.drafts.load(forOrgId: F.orgId), draft, "\(outcome.name): the same after a restart")
        }
    }

    /// A refusal of a later attempt says nothing about the first one.
    func test_refusedRetry_afterALostAnswer_keepsTheTextFixed() async throws {
        try self.serve(listing: ListedChat(content: "Etwas anderes"), lost: "/blubber-threads")
        let first = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)
        guard case let .incomplete(draft, _) = first else { return XCTFail("expected an unfinished draft") }
        try self.serve(listing: ListedChat(content: "Etwas anderes"))
        let flow = try XCTUnwrap(MockURLProtocol.handler)
        MockURLProtocol.handler = { req in
            guard req.httpMethod == "POST" else { return try flow(req) }
            return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 422), Data())
        }

        let second = await self.service.startPrivateChat(draft, orgId: F.orgId)

        guard case let .incomplete(retried, _) = second else { return XCTFail("expected an unfinished draft") }
        XCTAssertNotNil(retried.knownThreadIds)
    }

    func test_retry_withoutAnAnswerToTheSearch_createsNothing() async throws {
        try self.serve(listing: ListedChat(), lost: "/blubber-threads")
        let first = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)
        guard case let .incomplete(draft, _) = first else { return XCTFail("expected an unfinished draft") }
        MockURLProtocol.reset()
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!, status: 503), Data()) }

        let second = await self.service.startPrivateChat(draft, orgId: F.orgId)

        XCTAssertEqual(second, .incomplete(draft: draft, status: 503))
        XCTAssertTrue(self.posts(to: "").isEmpty)
    }

    func test_retry_afterALostMessageAnswer_doesNotPostItAgain() async throws {
        try self.serve(listing: ListedChat(), lost: "/comments")
        let first = await self.service.startPrivateChat(self.draft(), orgId: F.orgId)
        guard case let .incomplete(draft, _) = first else { return XCTFail("expected an unfinished draft") }
        XCTAssertNil(draft.postedMessage)
        self.serveFlow()
        let flow = try XCTUnwrap(MockURLProtocol.handler)
        MockURLProtocol.handler = { req in
            guard req.httpMethod == "GET", req.url?.path.hasSuffix("/comments") == true else { return try flow(req) }
            let list = #"{"data":[\#(Self.comment.dropFirst(8).dropLast())]}"#
            return (MockURLProtocol.jsonApiResponse(url: req.url!), Data(list.utf8))
        }

        let second = await self.service.startPrivateChat(draft, orgId: F.orgId)

        guard case .created = second else { return XCTFail("retry should finish the chat") }
        XCTAssertEqual(self.posts(to: "/comments").count, 1)
        let stored = try await self.comments.all(threadId: "t-1", orgId: F.orgId)
        XCTAssertEqual(stored.map(\.id), ["c-1"])
    }

    /// A step that cannot be noted must not be taken: after a restart nobody
    /// would know of it and a second chat would follow.
    func test_start_withoutRoomForTheDraft_sendsNothingAndFixesNothing() async {
        self.serveFlow()
        let service = self.makeService(draftStore: FullDraftStore())

        let result = await service.startPrivateChat(self.draft(), orgId: F.orgId)

        XCTAssertEqual(result, .incomplete(draft: self.draft(), status: nil))
        XCTAssertTrue(self.posts(to: "/blubber-threads").isEmpty)
    }

    /// The chat of an earlier attempt is gone: the next one starts anew.
    func test_retry_inAChatThatIsGone_forgetsIt() async {
        var draft = self.draft()
        draft.threadId = "t-gone"
        draft.knownThreadIds = []
        draft.possiblyInvitedIds = ["user-1"]
        draft.messageAttempted = true
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!, status: 404), Data()) }

        let result = await self.service.startPrivateChat(draft, orgId: F.orgId)

        XCTAssertEqual(result, .incomplete(draft: self.draft(), status: 404))
        XCTAssertEqual(self.drafts.load(forOrgId: F.orgId), self.draft())
    }

    /// A refused invitation says nothing about the chat itself.
    func test_retry_withARefusedInvitation_keepsTheChat() async {
        var draft = self.draft()
        draft.threadId = "t-1"
        MockURLProtocol.handler = { req in
            let isRefused = req.httpMethod == "POST"
            return (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: isRefused ? 403 : 200),
                Data((isRefused ? "" : Self.thread("t-1")).utf8)
            )
        }

        let result = await self.service.startPrivateChat(draft, orgId: F.orgId)

        XCTAssertEqual(result, .incomplete(draft: draft, status: 403))
    }

    // MARK: - Participants and following

    func test_participants_readNamesFromTheIncludedUsers() async throws {
        let json = """
        {"data":{"type":"blubber-threads","id":"t-1","attributes":{"name":"Chat","context-type":"private",
        "mkdate":"2026-09-20T09:00:00+02:00","chdate":"2026-09-20T09:00:00+02:00"}},
        "included":[{"type":"users","id":"u-2","attributes":{"formatted-name":"Lena Testfeld","username":"lena"}},
        {"type":"users","id":"u-1","attributes":{"formatted-name":"Alex Muster","username":"alex"}}]}
        """
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!), Data(json.utf8)) }

        let people = try await self.service.participants(threadId: "t-1", orgId: F.orgId)

        XCTAssertEqual(people.map(\.formattedName), ["Alex Muster", "Lena Testfeld"])
        XCTAssertEqual(people.first?.username, "alex")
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

/// A draft store on a full device.
private struct FullDraftStore: BlubberDraftStore {
    func load(forOrgId _: String) -> BlubberPrivateChatDraft? {
        nil
    }

    func save(_: BlubberPrivateChatDraft?, forOrgId _: String) throws {
        throw CocoaError(.fileWriteOutOfSpace)
    }
}
