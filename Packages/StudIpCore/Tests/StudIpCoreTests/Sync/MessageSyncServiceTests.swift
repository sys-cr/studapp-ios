//
//  MessageSyncServiceTests.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests against ``MessageSyncService``.
//
//  Two branches per sync run (`users/{id}/inbox` and
//  `users/{id}/outbox`), plus the initial `users/me` call to resolve
//  the current user – the `MockURLProtocol.handler` switches on the
//  request URL.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class MessageSyncServiceTests: StudIpTestCase {
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private static let orgId = "dev"
    private static let userId = "u-1"

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    // MARK: - Happy path

    func test_syncAggregated_persistsInboxAndOutbox() async throws {
        MockURLProtocol.handler = Self.makeRouter(
            inbox: Self.inboxJson,
            outbox: Self.outboxJson
        )

        let repo = InMemoryMessageRepository()
        let service = MessageSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: Self.baseURL,
                    tokenProvider: { "test-token" },
                    session: MockURLProtocol.makeSession()
                )
            },
            repository: repo
        )

        let result = await service.syncAggregated(orgId: Self.orgId)

        XCTAssertEqual(result.currentUserId, Self.userId)
        XCTAssertEqual(result.messageCount, 3) // 2 inbox + 1 outbox
        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertEqual(stored.count, 3)
        XCTAssertTrue(stored.contains(where: { $0.id == "m-in-1" && $0.senderId == "u-2" }))
        XCTAssertTrue(stored.contains(where: { $0.id == "m-out-1" && $0.senderId == Self.userId }))
    }

    // MARK: - Live single-message fetch (body never persisted)

    func test_fetchFullMessage_returnsSanitizedBody_andPersistsNothing() async throws {
        MockURLProtocol.handler = { req in
            let path = req.url?.path ?? ""
            if path.hasSuffix("/messages/m-detail") {
                return (
                    MockURLProtocol.jsonApiResponse(url: req.url!, status: 200),
                    Data(Self.singleMessageJson.utf8)
                )
            }
            return (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 404),
                Data(#"{"errors":[{"status":"404"}]}"#.utf8)
            )
        }

        let repo = InMemoryMessageRepository()
        let service = MessageSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: Self.baseURL,
                    tokenProvider: { "test-token" },
                    session: MockURLProtocol.makeSession()
                )
            },
            repository: repo
        )

        let message = try await service.fetchFullMessage(id: "m-detail", orgId: Self.orgId)

        let unwrapped = try XCTUnwrap(message)
        XCTAssertEqual(unwrapped.subject, "Detail")
        XCTAssertTrue(unwrapped.bodyHtml.contains("<p>geheim</p>"))
        XCTAssertFalse(unwrapped.bodyHtml.lowercased().contains("script"))
        // The live fetch must not write anything to the local store.
        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertTrue(stored.isEmpty, "live body fetch must not persist")
    }

    private static let singleMessageJson = #"""
    {
      "data": {
        "type": "messages",
        "id": "m-detail",
        "attributes": {
          "subject": "Detail",
          "message": "<p>geheim</p><script>alert(1)</script>",
          "is-read": false,
          "mkdate": "2026-05-10T10:00:00Z"
        }
      }
    }
    """#

    // MARK: - Outbox unavailable – inbox still persisted

    func test_syncAggregated_isBestEffort_outboxFailureDoesNotTankInbox() async throws {
        MockURLProtocol.handler = Self.makeRouter(
            inbox: Self.inboxJson,
            outboxStatus: 500
        )

        let repo = InMemoryMessageRepository()
        let service = MessageSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: Self.baseURL,
                    tokenProvider: { "test-token" },
                    session: MockURLProtocol.makeSession()
                )
            },
            repository: repo
        )

        let result = await service.syncAggregated(orgId: Self.orgId)

        // Inbox arrived, outbox swallowed – currentUserId still resolved.
        XCTAssertEqual(result.currentUserId, Self.userId)
        XCTAssertEqual(result.messageCount, 2)
        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertEqual(stored.count, 2)
    }

    // MARK: - Refresh of a large mailbox

    /// Stud.IP rejects `filter[updated_since]` on the mailbox routes, so a
    /// refresh must not page the whole mailbox (50 s for ~900 messages). A page
    /// that carries only known rows ends the run.
    func test_refresh_stopsAfterOnePageOfKnownMessages() async throws {
        let repo = InMemoryMessageRepository()
        for index in 0 ..< 30 {
            try await repo.upsert(Message(
                id: "m-\(index)", orgId: Self.orgId, subject: "Known", bodyHtml: "", bodyPlain: "",
                isRead: true, mkdate: .distantPast, chdate: .distantPast
            ))
        }
        MockURLProtocol.handler = Self.makeRouter(
            inbox: Self.knownInboxPageJson,
            outbox: Self.emptyPageJson
        )

        let result = try await (self.makeServiceAfterRecentFullSync(repo)).syncAggregated(orgId: Self.orgId)

        let secondPage = MockURLProtocol.recordedRequests.filter {
            ($0.url?.query ?? "").contains("offset%5D=30") || ($0.url?.query ?? "").contains("offset]=30")
        }
        XCTAssertTrue(secondPage.isEmpty, "a page of known rows must end the run")
        XCTAssertEqual(result.messageCount, 30)
        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertEqual(stored.count, 30, "a partial run must not delete cached rows")
    }

    /// Once a day the run pages everything, so server-side deletions land.
    func test_refresh_pagesEverything_whenAFullFetchIsDue() async throws {
        let repo = InMemoryMessageRepository()
        for index in 0 ..< 30 {
            try await repo.upsert(Message(
                id: "m-\(index)", orgId: Self.orgId, subject: "Known", bodyHtml: "", bodyPlain: "",
                isRead: true, mkdate: .distantPast, chdate: .distantPast
            ))
        }
        MockURLProtocol.handler = Self.makeRouter(
            inbox: Self.knownInboxPageJson,
            outbox: Self.emptyPageJson
        )

        // No recorded run at all → a full fetch is due.
        _ = await self.makeService(repo).syncAggregated(orgId: Self.orgId)

        let secondPage = MockURLProtocol.recordedRequests.filter {
            ($0.url?.query ?? "").contains("offset%5D=30")
        }
        XCTAssertFalse(secondPage.isEmpty, "a due full fetch must page on")
    }

    /// An oldest-first route must keep paging: its first page is the oldest
    /// mail, so stopping there would never reach the new messages.
    func test_refresh_keepsPaging_whenPageIsOldestFirst() async throws {
        let repo = InMemoryMessageRepository()
        for index in 0 ..< 30 {
            try await repo.upsert(Message(
                id: "m-\(index)", orgId: Self.orgId, subject: "Known", bodyHtml: "", bodyPlain: "",
                isRead: true, mkdate: .distantPast, chdate: .distantPast
            ))
        }
        MockURLProtocol.handler = { req in
            let url = req.url!
            let path = url.path
            let isSecondPage = (url.query ?? "").contains("offset%5D=30")
            let body: String = switch true {
            case path.hasSuffix("/users/me"): Self.usersMeJson
            case path.contains("/inbox"): isSecondPage ? Self.ascendingSecondPageJson : Self.ascendingInboxPageJson
            default: Self.emptyPageJson
            }
            return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(body.utf8))
        }

        let result = try await (self.makeServiceAfterRecentFullSync(repo)).syncAggregated(orgId: Self.orgId)

        XCTAssertEqual(result.messageCount, 31, "the second page must still be fetched")
        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertTrue(stored.contains { $0.id == "m-new" })
    }

    /// A message read on the web must not keep its unread badge until
    /// the weekly full fetch. A known page whose read state changed does not
    /// end the run.
    func test_refresh_keepsPaging_whenReadStateChangedOnAKnownPage() async throws {
        let repo = InMemoryMessageRepository()
        for index in 0 ..< 30 {
            try await repo.upsert(Message(
                id: "m-\(index)", orgId: Self.orgId, subject: "Known", bodyHtml: "", bodyPlain: "",
                isRead: false, mkdate: .distantPast, chdate: .distantPast
            ))
        }
        MockURLProtocol.handler = Self.makeRouter(inbox: Self.knownInboxPageJson, outbox: Self.emptyPageJson)

        _ = try await (self.makeServiceAfterRecentFullSync(repo)).syncAggregated(orgId: Self.orgId)

        XCTAssertFalse(Self.secondInboxPageRequests().isEmpty, "a changed read state must page on")
        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertTrue(stored.allSatisfy(\.isRead), "the read state from the server must land")
    }

    /// Mail of the recent window is always walked, even when the first
    /// page looks settled – that is where read-state changes happen.
    func test_refresh_keepsPaging_whileThePageIsRecent() async throws {
        let repo = InMemoryMessageRepository()
        for index in 0 ..< 30 {
            try await repo.upsert(Message(
                id: "m-\(index)", orgId: Self.orgId, subject: "Known", bodyHtml: "", bodyPlain: "",
                isRead: true, mkdate: .distantPast, chdate: .distantPast
            ))
        }
        let yesterday = DeltaSyncFilter.iso8601.string(from: Date(timeIntervalSinceNow: -24 * 3_600))
        MockURLProtocol.handler = Self.makeRouter(
            inbox: Self.knownInboxPage(mkdate: yesterday),
            outbox: Self.emptyPageJson
        )

        _ = try await (self.makeServiceAfterRecentFullSync(repo)).syncAggregated(orgId: Self.orgId)

        XCTAssertFalse(Self.secondInboxPageRequests().isEmpty, "a page of recent mail must not end the run")
    }

    private static func secondInboxPageRequests() -> [URLRequest] {
        MockURLProtocol.recordedRequests.filter {
            ($0.url?.path ?? "").contains("/inbox")
                && (($0.url?.query ?? "").contains("offset%5D=30") || ($0.url?.query ?? "").contains("offset]=30"))
        }
    }

    /// One page of 30 known messages, with a next link the run must not follow.
    private static let knownInboxPageJson = knownInboxPage(mkdate: "2026-01-01T10:00:00Z")

    private static func knownInboxPage(mkdate: String) -> String {
        let items = (0 ..< 30).map { index in
            let attributes = "\"subject\":\"Known\",\"message\":\"body\","
                + "\"is-read\":true,\"mkdate\":\"\(mkdate)\""
            let sender = "\"sender\":{\"data\":{\"type\":\"users\",\"id\":\"u-2\"}}"
            return "{\"type\":\"messages\",\"id\":\"m-\(index)\",\"attributes\":{\(attributes)},"
                + "\"relationships\":{\(sender)}}"
        }.joined(separator: ",")
        let next = "\(baseURL)users/\(userId)/inbox?page%5Boffset%5D=30&page%5Blimit%5D=30"
        return "{\"data\":[\(items)],\"links\":{\"next\":\"\(next)\"}}"
    }

    /// Page one of an ascending route: 30 known rows, oldest first, followed by
    /// a page with a new message.
    private static var ascendingInboxPageJson: String {
        let items = (0 ..< 30).map { index in
            Self.messageJson(id: "m-\(index)", subject: "Known", minutes: index)
        }.joined(separator: ",")
        let next = "\(baseURL)users/\(userId)/inbox?page%5Boffset%5D=30&page%5Blimit%5D=30"
        return "{\"data\":[\(items)],\"links\":{\"next\":\"\(next)\"}}"
    }

    /// The page the ascending route hands out second.
    private static var ascendingSecondPageJson: String {
        "{\"data\":[\(messageJson(id: "m-new", subject: "New", minutes: 59))]}"
    }

    private static func messageJson(id: String, subject: String, minutes: Int) -> String {
        let stamp = String(format: "2026-01-01T10:%02d:00Z", minutes)
        let attributes = "\"subject\":\"\(subject)\",\"message\":\"body\","
            + "\"is-read\":true,\"mkdate\":\"\(stamp)\""
        let sender = "\"sender\":{\"data\":{\"type\":\"users\",\"id\":\"u-2\"}}"
        return "{\"type\":\"messages\",\"id\":\"\(id)\",\"attributes\":{\(attributes)},"
            + "\"relationships\":{\(sender)}}"
    }

    private static let emptyPageJson = #"{"data":[]}"#

    // MARK: - Server-side deletions

    private static let staleMessage = Message(
        id: "m-deleted", orgId: orgId, subject: "Deleted", bodyHtml: "", bodyPlain: "",
        isRead: true, mkdate: .distantPast, chdate: .distantPast
    )

    /// A service whose last full fetch is minutes old, so a refresh may take
    /// the shortcut. Without that record every run pages everything.
    private func makeServiceAfterRecentFullSync(_ repo: InMemoryMessageRepository) async throws -> MessageSyncService {
        let operations = InMemorySyncOperationRepository()
        let recent = Date(timeIntervalSinceNow: -300)
        try await operations.upsert(SyncOperation(
            orgId: Self.orgId,
            resource: .messages,
            lastSuccessAt: recent,
            lastAttemptAt: recent,
            status: .idle,
            lastFullSyncAt: recent
        ))
        return MessageSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: Self.baseURL,
                    tokenProvider: { "test-token" },
                    session: MockURLProtocol.makeSession()
                )
            },
            repository: repo,
            syncOperationRepository: operations
        )
    }

    private func makeService(_ repo: InMemoryMessageRepository) -> MessageSyncService {
        MessageSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: Self.baseURL,
                    tokenProvider: { "test-token" },
                    session: MockURLProtocol.makeSession()
                )
            },
            repository: repo,
            syncOperationRepository: InMemorySyncOperationRepository()
        )
    }

    func test_fullFetch_bothBranchesSucceed_removesDeletedMessages() async throws {
        MockURLProtocol.handler = Self.makeRouter(inbox: Self.inboxJson, outbox: Self.outboxJson)
        let repo = InMemoryMessageRepository()
        try await repo.upsert(Self.staleMessage)

        await self.makeService(repo).syncAggregated(orgId: Self.orgId)

        let ids = try await repo.all(forOrgId: Self.orgId).map(\.id)
        XCTAssertEqual(Set(ids), ["m-in-1", "m-in-2", "m-out-1"])
    }

    func test_fullFetch_outboxFails_deletesNothing() async throws {
        MockURLProtocol.handler = Self.makeRouter(inbox: Self.inboxJson, outboxStatus: 500)
        let repo = InMemoryMessageRepository()
        try await repo.upsert(Self.staleMessage)

        await self.makeService(repo).syncAggregated(orgId: Self.orgId)

        let ids = try await repo.all(forOrgId: Self.orgId).map(\.id)
        XCTAssertTrue(ids.contains("m-deleted"), "a partial result must never delete cached rows")
    }

    func test_fullFetch_outboxRouteMissing_stillReconciles() async throws {
        MockURLProtocol.handler = Self.makeRouter(inbox: Self.inboxJson, outboxStatus: 404)
        let repo = InMemoryMessageRepository()
        try await repo.upsert(Self.staleMessage)

        await self.makeService(repo).syncAggregated(orgId: Self.orgId)

        let ids = try await repo.all(forOrgId: Self.orgId).map(\.id)
        XCTAssertEqual(Set(ids), ["m-in-1", "m-in-2"])
    }

    /// A transient 403/404 on the outbox is tolerated (old installs
    /// lack the route), but it must not count as "no sent messages": the
    /// reconcile of a full fetch kept deleting every sent message.
    func test_fullFetch_outboxTemporarilyForbidden_keepsSentMessages() async throws {
        MockURLProtocol.handler = Self.makeRouter(inbox: Self.inboxJson, outboxStatus: 403)
        let repo = InMemoryMessageRepository()
        try await repo.upsert(Self.staleMessage)
        try await repo.upsert(Message(
            id: "m-sent", orgId: Self.orgId, subject: "Sent", bodyHtml: "", bodyPlain: "",
            senderId: Self.userId, isRead: true, mkdate: .distantPast, chdate: .distantPast
        ))

        await self.makeService(repo).syncAggregated(orgId: Self.orgId)

        let ids = try await repo.all(forOrgId: Self.orgId).map(\.id)
        XCTAssertEqual(Set(ids), ["m-in-1", "m-in-2", "m-sent"], "sent mail stays, the deleted inbox row goes")
    }

    // MARK: - Routing helper

    /// Builds a `MockURLProtocol.handler` that dispatches by the
    /// request path. Three endpoints in play:
    ///   - `/users/me`            → returns the user resource for `userId`
    ///   - `/users/{id}/inbox`    → `inbox` JSON if set, else `outboxStatus`
    ///   - `/users/{id}/outbox`   → `outbox` JSON if set, else `outboxStatus`
    private static func makeRouter(
        inbox: String? = nil,
        outbox: String? = nil,
        inboxStatus: Int = 200,
        outboxStatus: Int = 200
    ) -> @Sendable (URLRequest) -> (HTTPURLResponse, Data) {
        { req in
            let path = req.url?.path ?? ""
            if path.hasSuffix("/users/me") {
                return (
                    MockURLProtocol.jsonApiResponse(url: req.url!, status: 200),
                    Data(self.usersMeJson.utf8)
                )
            }
            if path.contains("/inbox") {
                if let inbox {
                    return (
                        MockURLProtocol.jsonApiResponse(url: req.url!, status: inboxStatus),
                        Data(inbox.utf8)
                    )
                }
                return (
                    MockURLProtocol.jsonApiResponse(url: req.url!, status: inboxStatus),
                    Data(#"{"errors":[{"status":"\#(inboxStatus)"}]}"#.utf8)
                )
            }
            if path.contains("/outbox") {
                if let outbox {
                    return (
                        MockURLProtocol.jsonApiResponse(url: req.url!, status: outboxStatus),
                        Data(outbox.utf8)
                    )
                }
                return (
                    MockURLProtocol.jsonApiResponse(url: req.url!, status: outboxStatus),
                    Data(#"{"errors":[{"status":"\#(outboxStatus)"}]}"#.utf8)
                )
            }
            return (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 404),
                Data(#"{"errors":[{"status":"404"}]}"#.utf8)
            )
        }
    }

    // MARK: - Fixtures

    private static let usersMeJson = #"""
    {
      "data": {
        "type": "users",
        "id": "u-1",
        "attributes": {
          "username": "dev_student",
          "formatted-name": "Dev Student"
        }
      }
    }
    """#

    private static let inboxJson = #"""
    {
      "data": [
        {
          "type": "messages",
          "id": "m-in-1",
          "attributes": {
            "subject": "Hello",
            "message": "Welcome to the course",
            "is-read": false,
            "mkdate": "2026-05-10T10:00:00Z"
          },
          "relationships": {
            "sender": {
              "data": { "type": "users", "id": "u-2" }
            }
          }
        },
        {
          "type": "messages",
          "id": "m-in-2",
          "attributes": {
            "subject": "Reminder",
            "message": "Submission deadline tomorrow",
            "is-read": true,
            "mkdate": "2026-05-09T08:00:00Z"
          },
          "relationships": {
            "sender": {
              "data": { "type": "users", "id": "u-3" }
            }
          }
        }
      ],
      "links": {
        "self": "https://hs.example/jsonapi.php/v1/users/u-1/inbox",
        "next": null
      }
    }
    """#

    private static let outboxJson = #"""
    {
      "data": [
        {
          "type": "messages",
          "id": "m-out-1",
          "attributes": {
            "subject": "Question",
            "message": "Could you clarify the assignment?",
            "is-read": true,
            "mkdate": "2026-05-11T12:00:00Z"
          },
          "relationships": {
            "sender": {
              "data": { "type": "users", "id": "u-1" }
            }
          }
        }
      ],
      "links": {
        "self": "https://hs.example/jsonapi.php/v1/users/u-1/outbox",
        "next": null
      }
    }
    """#
}

// MARK: - In-memory repository mock

private actor InMemoryMessageRepository: MessageRepository {
    private var storage: [String: Message] = [:] // key = "\(orgId)|\(id)"

    private func key(_ id: String, _ orgId: String) -> String {
        "\(orgId)|\(id)"
    }

    func upsert(_ message: Message) async throws {
        self.storage[self.key(message.id, message.orgId)] = message
    }

    func upsertAll(_ messages: [Message]) async throws {
        for m in messages {
            self.storage[self.key(m.id, m.orgId)] = m
        }
    }

    func find(id: String, orgId: String) async throws -> Message? {
        self.storage[self.key(id, orgId)]
    }

    func all(forOrgId orgId: String) async throws -> [Message] {
        self.storage.values.filter { $0.orgId == orgId }.sorted { $0.mkdate > $1.mkdate }
    }

    func setRead(_ value: Bool, forId id: String, orgId: String) async throws {
        guard let existing = self.storage[self.key(id, orgId)] else { return }
        self.storage[self.key(id, orgId)] = existing.withIsRead(value)
    }

    func reconcileAll(_ messages: [Message], orgId: String) async throws {
        let keep = Set(messages.map(\.id))
        self.storage = self.storage.filter { $0.value.orgId != orgId || keep.contains($0.value.id) }
        try await self.upsertAll(messages)
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.storage = self.storage.filter { $0.value.orgId != orgId }
    }
}
