//
//  BlubberConversationModelsTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Starting a chat and managing its people: a retry sends what is on
//  screen, and failures do not look like empty lists.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class BlubberConversationModelsTests: XCTestCase {
    private var drafts = StubDraftStore()

    override func setUp() async throws {
        CannedServer.reset()
        self.drafts = StubDraftStore()
    }

    override func tearDown() async throws {
        CannedServer.reset()
    }

    // MARK: - New chat

    func test_retryAfterAFailedStart_sendsTheEditedPeopleAndText() async {
        let bodies = Bodies()
        Self.serve(failing: "POST https://hs.example/jsonapi.php/v1/blubber-threads", status: 422, bodies: bodies)
        let model = self.newChat()
        model.toggle(.stub("u1"))
        model.toggle(.stub("u2"))
        model.message = "alt"
        _ = await model.send()
        XCTAssertTrue(model.isRetry)
        XCTAssertTrue(model.canEditMessage)

        model.toggle(.stub("u1"))
        model.message = "neu"
        Self.serve(failing: nil, bodies: bodies)
        let thread = await model.send()

        XCTAssertNotNil(thread)
        XCTAssertFalse(bodies.invitations.contains("u1"), "the removed person must not be invited")
        XCTAssertTrue(bodies.invitations.contains("u2"))
        XCTAssertTrue(bodies.comments.contains("neu"))
        XCTAssertFalse(bodies.comments.contains("alt"))
    }

    /// Stud.IP may have the chat although it answered with an error; another
    /// text would create a second one.
    func test_startWithoutAClearAnswer_locksTheText_alsoInAReopenedForm() async {
        let bodies = Bodies()
        Self.serve(failing: "POST https://hs.example/jsonapi.php/v1/blubber-threads", bodies: bodies)
        let model = self.newChat()
        model.toggle(.stub("u1"))
        model.message = "Hallo"
        _ = await model.send()

        XCTAssertFalse(model.canEditMessage)
        XCTAssertTrue(model.canEditRecipients)
        let reopened = self.newChat()
        await reopened.restore()
        XCTAssertFalse(reopened.canEditMessage)

        reopened.message = "anders"
        Self.serve(failing: nil, bodies: bodies)
        _ = await reopened.send()
        XCTAssertTrue(bodies.comments.contains("Hallo"))
    }

    func test_refusedInvitation_locksTheText_butNotThePeople() async {
        let bodies = Bodies()
        Self.serve(failing: "/relationships/mentions", status: 403, bodies: bodies)
        let model = self.newChat()
        model.toggle(.stub("u1"))
        model.toggle(.stub("u2"))
        model.message = "Hallo"
        _ = await model.send()

        XCTAssertFalse(model.canEditMessage)
        XCTAssertTrue(model.canEditRecipients)
        model.toggle(.stub("u1"))
        bodies.reset()
        Self.serve(failing: nil, bodies: bodies)
        _ = await model.send()

        XCTAssertFalse(bodies.invitations.contains("u1"))
        XCTAssertTrue(bodies.invitations.contains("u2"))
    }

    /// The person may be in the chat already and would read the message.
    func test_invitationWithoutAnAnswer_keepsWhoItWentTo_alsoInAReopenedForm() async {
        let bodies = Bodies()
        Self.serve(failing: "/relationships/mentions", bodies: bodies)
        let closed = self.newChat()
        closed.toggle(.stub("u1"))
        closed.message = "Hallo"
        _ = await closed.send()
        let model = self.newChat()
        await model.restore()

        XCTAssertTrue(model.hasPossiblyInvited)
        XCTAssertFalse(model.canRemove(.stub("u1")))
        model.toggle(.stub("u1"))
        model.toggle(.stub("u2"))
        XCTAssertEqual(model.selected.map(\.id), ["u1", "u2"], "people can still be added")
        model.toggle(.stub("u2"))
        XCTAssertEqual(model.selected.map(\.id), ["u1"], "and those added be removed again")
    }

    func test_failedFirstMessage_locksThePeople() async {
        Self.serve(failing: "/comments", bodies: Bodies())
        let model = self.newChat()
        model.toggle(.stub("u1"))
        model.message = "Hallo"
        _ = await model.send()

        XCTAssertFalse(model.canEditRecipients)
        model.toggle(.stub("u1"))
        XCTAssertEqual(model.selected.map(\.id), ["u1"], "an invited person cannot be taken back")
    }

    func test_reopenedForm_showsTheUnfinishedChat() async {
        Self.serve(failing: "/comments", bodies: Bodies())
        let closed = self.newChat()
        closed.toggle(.stub("u1"))
        closed.message = "Hallo"
        _ = await closed.send()

        let reopened = self.newChat()
        await reopened.restore()

        XCTAssertTrue(reopened.isRetry)
        XCTAssertEqual(reopened.selected, [.stub("u1")])
        XCTAssertEqual(reopened.message, "Hallo")
        XCTAssertFalse(reopened.canEditRecipients)

        await reopened.discard()
        XCTAssertFalse(reopened.isRetry)
        XCTAssertTrue(reopened.selected.isEmpty && reopened.message.isEmpty)
        let next = self.newChat()
        await next.restore()
        XCTAssertFalse(next.isRetry)
    }

    /// What is typed while the attempt of a closed form still runs would be
    /// lost or start a second chat.
    func test_formOpenedDuringAnAttempt_isLockedUntilItEnded() async {
        Self.serve(failing: "/relationships/mentions", bodies: Bodies())
        CannedServer.hold("POST")
        let service = self.service()
        let closed = self.newChat(service)
        closed.toggle(.stub("u1"))
        closed.message = "Hallo"
        let attempt = Task { await closed.send() }
        await CannedServer.waitForRequest(containing: "POST")

        let reopened = self.newChat(service)
        let restoring = Task { await reopened.restore() }
        while reopened.isRestoring == false {
            await Task.yield()
        }
        reopened.toggle(.stub("u2"))
        XCTAssertTrue(reopened.selected.isEmpty)
        XCTAssertFalse(reopened.canEditMessage)
        XCTAssertFalse(reopened.canSend)

        CannedServer.release("POST")
        _ = await attempt.value
        await restoring.value
        XCTAssertFalse(reopened.isRestoring)
        XCTAssertEqual(reopened.message, "Hallo")
        XCTAssertTrue(reopened.canSend)
    }

    func test_restore_leavesAChatBeingWrittenAlone() async {
        self.drafts.save(BlubberPrivateChatDraft(participants: [.stub("u1")], message: "alt"), forOrgId: "org")
        let model = self.newChat()
        model.message = "neu"

        await model.restore()

        XCTAssertEqual(model.message, "neu")
        XCTAssertFalse(model.isRetry)
    }

    func test_removingTheChatWidget_forgetsTheUnfinishedChat() async throws {
        let store = FileBlubberDraftStore()
        try store.save(BlubberPrivateChatDraft(participants: [.stub("u1")], message: "alt"), forOrgId: "widget-probe")

        await AppDependencies.makeDefault().deleteLocalBlubberData(orgId: "widget-probe")

        XCTAssertNil(store.load(forOrgId: "widget-probe"))
    }

    // MARK: - Participants

    func test_failedParticipantsLoad_isAnError_andRetryClearsIt() async {
        CannedServer.respond { _ in .offline }
        let model = self.participants()
        await model.load()
        XCTAssertTrue(model.loadFailed)

        CannedServer.respond { _ in .init(json: Self.threadJson) }
        await model.load()
        XCTAssertFalse(model.loadFailed)
    }

    func test_secondTapWhileInviting_sendsNoSecondInvitation() async {
        CannedServer.respond { request in
            request.httpMethod == "POST" ? .init(status: 204, json: "") : .init(json: Self.threadJson)
        }
        CannedServer.hold("POST")
        let model = self.participants()
        let first = Task { await model.invite(.stub("u1")) }
        await CannedServer.waitForRequest(containing: "POST")

        await model.invite(.stub("u1"))
        CannedServer.release("POST")
        await first.value

        XCTAssertEqual(CannedServer.requestCount(containing: "POST"), 1)
        XCTAssertFalse(model.isInviting)
    }

    func test_peopleSearchWithoutAnAnswer_isAnError() async {
        let offline = StubUserSearch(onSearch: { _ in throw URLError(.notConnectedToInternet) })
        let participants = self.participants(search: offline)
        participants.query = "Muster"
        await participants.search()
        XCTAssertTrue(participants.searchFailed)

        let form = self.newChat(search: offline)
        form.query = "Muster"
        await form.search()
        XCTAssertTrue(form.searchFailed)
        form.query = ""
        await form.search()
        XCTAssertFalse(form.searchFailed)
    }

    func test_closingTheForm_asksOnlyWhenSomethingWouldBeLost() async {
        Self.serve(failing: "/relationships/mentions", bodies: Bodies())
        let model = self.newChat()
        XCTAssertFalse(model.hasUnsavedInput)
        model.toggle(.stub("u1"))
        XCTAssertTrue(model.hasUnsavedInput)
        model.message = "Hallo"

        _ = await model.send()

        XCTAssertNotNil(model.draft)
        XCTAssertFalse(model.hasUnsavedInput, "the attempt is stored and comes back")
    }

    // MARK: - Fixtures

    private nonisolated static let threadJson = """
    {"data":{"type":"blubber-threads","id":"t1","attributes":{"name":"Chat","context-type":"private",
    "mkdate":"2026-09-20T09:00:00+02:00","chdate":"2026-09-20T09:00:00+02:00"}}}
    """

    private nonisolated static let commentJson = """
    {"data":{"type":"blubber-comments","id":"c1","attributes":{"content":"x","content-html":"x",
    "is-writable":true,"mkdate":"2026-09-20T09:04:11+02:00","chdate":"2026-09-20T09:04:11+02:00"}}}
    """

    private static func serve(failing part: String?, status: Int = 500, bodies: Bodies) {
        CannedServer.respond { request in
            let text = CannedServer.text(request)
            if let part, text.contains(part) { return .init(
                status: status,
                json: #"{"errors":[{"status":"\#(status)"}]}"#
            ) }
            if text.hasSuffix("/relationships/mentions") {
                bodies.note(request, isInvitation: true)
                return .init(status: 204, json: "")
            }
            if request.httpMethod == "POST", text.hasSuffix("/comments") {
                bodies.note(request, isInvitation: false)
                return .init(status: 201, json: Self.commentJson)
            }
            if text.hasSuffix("/users/me") {
                return .init(json: #"{"data":{"type":"users","id":"me","attributes":{"username":"me"}}}"#)
            }
            if request.httpMethod == "GET", request.url?.path.hasSuffix("/blubber-threads") == true {
                return .init(json: #"{"data":[]}"#)
            }
            return .init(json: Self.threadJson)
        }
    }

    private func service() -> BlubberConversationService {
        let client = CannedServer.client()
        return BlubberConversationService(
            clientProvider: { _ in client },
            threadRepository: EmptyThreads(),
            commentRepository: InMemoryComments(),
            draftStore: self.drafts
        )
    }

    private func newChat(
        _ service: BlubberConversationService? = nil, search: StubUserSearch = StubUserSearch()
    ) -> BlubberNewChatModel {
        BlubberNewChatModel(
            conversationService: service ?? self.service(), userSearchRepository: search, orgId: "org"
        )
    }

    private func participants(search: StubUserSearch = StubUserSearch()) -> BlubberParticipantsModel {
        BlubberParticipantsModel(
            conversationService: self.service(), userSearchRepository: search, threadId: "t1", orgId: "org"
        )
    }
}

/// Used from the service's actor while the test waits for it.
final class StubDraftStore: BlubberDraftStore, @unchecked Sendable {
    private var draft: BlubberPrivateChatDraft?

    func load(forOrgId _: String) -> BlubberPrivateChatDraft? {
        self.draft
    }

    func save(_ draft: BlubberPrivateChatDraft?, forOrgId _: String) {
        self.draft = draft
    }
}

/// Request bodies as text, written on URL-loading threads.
private final class Bodies: @unchecked Sendable {
    private let lock = NSLock()
    private var invited = ""
    private var commented = ""

    var invitations: String {
        self.lock.withLock { self.invited }
    }

    var comments: String {
        self.lock.withLock { self.commented }
    }

    func reset() {
        self.lock.withLock {
            self.invited = ""
            self.commented = ""
        }
    }

    func note(_ request: URLRequest, isInvitation: Bool) {
        let text = Self.body(of: request)
        self.lock.withLock {
            if isInvitation { self.invited += text } else { self.commented += text }
        }
    }

    /// A URLProtocol sees the body as a stream.
    private static func body(of request: URLRequest) -> String {
        guard let stream = request.httpBodyStream else {
            return String(bytes: request.httpBody ?? Data(), encoding: .utf8) ?? ""
        }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            data.append(buffer, count: count)
        }
        return String(bytes: data, encoding: .utf8) ?? ""
    }
}
