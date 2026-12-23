//
//  MailboxPageSizeTests.swift
//  StudIpCore / Tests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Stud.IP documents `page[limit]=30` and names no upper bound, so the
//  mailbox asks for more and takes what it gets. A server that refuses the
//  value must not cost the run – nor be mistaken for one that rejects the
//  `updated_since` filter.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class MailboxPageSizeTests: StudIpTestCase {
    // Deliberately not the "dev" id the other suites use: the capability
    // store is process-wide and backed by UserDefaults, so two classes
    // sharing an id would clear each other's state while running in
    // parallel.
    private static let orgId = "org-page-size"
    private static let userId = "u-1"
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
        // The capability store persists in UserDefaults, so a flag set by an
        // earlier run of this test survives the process. Without clearing it
        // the service would skip the filter from the start and the test would
        // pass without ever touching the path it is about.
        await SyncCapabilityStore.shared.clear(orgId: Self.filterRefuserOrgId)
        await SyncCapabilityStore.shared.clear(orgId: Self.orgId)
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        await SyncCapabilityStore.shared.clear(orgId: Self.filterRefuserOrgId)
        await SyncCapabilityStore.shared.clear(orgId: Self.orgId)
        try await super.tearDown()
    }

    func test_serverRefusingTheLargerPageSize_stillDeliversTheMailbox() async {
        MockURLProtocol.handler = Self.routerRefusingLargePages()
        let repository = CollectingMessageRepository()
        let client = Self.makeClient()
        let service = self.makeService(repository: repository, client: client)

        let result = await service.syncAggregated(orgId: Self.orgId)

        XCTAssertEqual(
            result.messageCount, 1,
            "both branches have to recover, whichever of them triggers the fallback"
        )
        // Inbox and outbox run concurrently, so how many of them still send
        // the larger size before the first refusal lands is a race – at most
        // one per branch. What has to hold is that the organisation keeps the
        // answer, so a later run asks only with the accepted size.
        XCTAssertEqual(Set(Self.pageLimits()), ["30"], "the mailbox asks with its own ceiling")

        // A second service on the same client, as the app's factory hands it
        // out: calling the same service again would only join the run that
        // just finished and send nothing.
        MockURLProtocol.recordedRequests = []
        let later = self.makeService(repository: CollectingMessageRepository(), client: client)
        _ = await later.syncAggregated(orgId: Self.orgId)

        XCTAssertEqual(
            Set(Self.pageLimits()), ["30"],
            "a later run must not probe the refused size again"
        )
        let rejected = await SyncCapabilityStore.shared.isUpdatedSinceRejected(
            orgId: Self.orgId, resource: .messages
        )
        XCTAssertFalse(rejected, "a refused page size must not be read as a refused filter")
    }

    /// The first round of a mailbox a server cannot assemble ends in a 500
    /// that the repeated round repairs; only a lasting failure is reported.
    func test_repairedMailboxError_isNoProblem_aLastingOneIs() async {
        for (failures, expected) in [(1, 0), (100, 1)] {
            MockURLProtocol.reset()
            let remaining = LockedValue(failures)
            MockURLProtocol.handler = { request in
                let url = request.url!
                if url.path.hasSuffix("/users/me") {
                    return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(Self.usersMeJson.utf8))
                }
                var fails = false
                if url.path.contains("/inbox") {
                    remaining.mutate { fails = $0 > 0; $0 -= 1 }
                }
                let body = fails ? #"{"errors":[{"status":"500"}]}"# : Self.mailboxJson(for: url)
                return (MockURLProtocol.jsonApiResponse(url: url, status: fails ? 500 : 200), Data(body.utf8))
            }
            let problems = LockedValue(0)
            let client = JsonApiClient(
                baseURL: Self.baseURL,
                tokenProvider: { "test-token" },
                onProblem: { _, _ in problems.mutate { $0 += 1 } },
                session: MockURLProtocol.makeSession()
            )
            _ = await self.makeService(repository: CollectingMessageRepository(), client: client)
                .syncAggregated(orgId: Self.orgId)
            XCTAssertEqual(problems.value, expected, "\(failures) failures")
        }
    }

    func test_serverAcceptingTheLargerPageSize_keepsIt() async {
        MockURLProtocol.handler = Self.routerAcceptingEverything()
        let client = Self.makeClient()
        let service = self.makeService(repository: CollectingMessageRepository(), client: client)

        _ = await service.syncAggregated(orgId: Self.orgId)

        let sizeAfterRun = await client.pageSize()
        XCTAssertEqual(sizeAfterRun, 200, "nothing to retract")
        XCTAssertEqual(Set(Self.pageLimits()), ["30"], "the mailbox asks for less anyway")
    }

    /// The sender arrives as a relationship; its name comes with
    /// `include=sender` in the compound document and is stored with the row.
    func test_senderNameComesFromTheIncludedUser() async throws {
        MockURLProtocol.handler = { request in
            let url = request.url!
            if url.path.hasSuffix("/users/me") {
                return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(Self.usersMeJson.utf8))
            }
            guard url.path.contains("/inbox") else {
                return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(#"{"data":[]}"#.utf8))
            }
            let body = #"""
            {
              "data": [{
                "type": "messages", "id": "m-1",
                "attributes": {"subject": "Hallo", "message": "Text", "is-read": false, "mkdate": "2026-05-10T10:00:00Z"},
                "relationships": {"sender": {"data": {"type": "users", "id": "u-2"}}}
              }],
              "included": [{"type": "users", "id": "u-2", "attributes": {"formatted-name": "Ada Lovelace"}}]
            }
            """#
            return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(body.utf8))
        }
        let repository = CollectingMessageRepository()

        _ = await self.makeService(repository: repository).syncAggregated(orgId: Self.orgId)

        let stored = try await repository.all(forOrgId: Self.orgId)
        XCTAssertEqual(stored.first?.senderId, "u-2")
        XCTAssertEqual(stored.first?.senderName, "Ada Lovelace")
        let inboxQuery = MockURLProtocol.recordedRequests
            .compactMap(\.url)
            .first { $0.path.contains("/inbox") }?.query
        XCTAssertTrue(inboxQuery?.contains("include=sender") == true, "the mailbox asks for the sender")
    }

    /// The sequence at a site that refuses the filter: the
    /// mailbox is asked with `filter[updated_since]` and the larger page,
    /// the server refuses and names the filter, the run drops the filter and
    /// succeeds. What must not happen on the way is the organisation losing
    /// its page size – the file sync shares it and would page in 30s again.
    func test_refusedFilterSequence_recoversWithoutLosingThePageSize() async {
        MockURLProtocol.handler = Self.routerRefusingTheFilterOnly()
        let repository = CollectingMessageRepository()
        let anHourAgo = Self.now.addingTimeInterval(-3_600)
        let client = Self.makeClient()
        let service = self.makeService(
            repository: repository,
            priorSync: SyncOperation(
                orgId: Self.filterRefuserOrgId,
                resource: .messages,
                lastSuccessAt: anHourAgo,
                lastAttemptAt: anHourAgo,
                filterUpdatedSince: anHourAgo,
                status: .idle,
                failureReason: nil,
                failureCount: 0,
                lastFullSyncAt: anHourAgo
            ),
            client: client
        )

        let result = await service.syncAggregated(orgId: Self.filterRefuserOrgId)

        XCTAssertGreaterThan(result.messageCount, 0, "dropping the filter has to carry the run")
        XCTAssertFalse(Self.pageLimits().isEmpty, "the mailbox was asked at all")
        XCTAssertTrue(
            Self.sentQueries().contains { $0.contains("updated_since") },
            "the run has to have sent the filter, otherwise this proves nothing"
        )
        let sizeAfterRun = await client.pageSize()
        XCTAssertEqual(
            sizeAfterRun, 200,
            "a filter rejection must not cost the organisation its page size"
        )
        let rejected = await SyncCapabilityStore.shared.isUpdatedSinceRejected(
            orgId: Self.filterRefuserOrgId, resource: .messages
        )
        XCTAssertTrue(rejected, "the filter is what gets remembered as unusable")
    }

    /// The contract the concurrent branches rely on: only the first caller
    /// gets `true`, so everyone else has to recognise a retry is worthwhile
    /// from the size having changed. Whether a branch wins the race is
    /// timing, so this pins the rule rather than the race.
    func test_loserOfTheRaceCanStillTellTheSizeChanged() async {
        let client = Self.makeClient()
        let attempted = await client.pageSize()
        let refusal = JsonApiError(status: 400, code: "bad_request", title: "page[limit] not served")

        let first = await client.demotePageSize(after: refusal)
        let second = await client.demotePageSize(after: refusal)

        XCTAssertTrue(first, "the first caller lowers the size")
        XCTAssertFalse(second, "there is nothing left to lower")
        let current = await client.pageSize()
        XCTAssertNotEqual(current, attempted, "the second caller can see it and repeat its request")
    }

    /// A site can serve 200 on the file routes and still answer the mailbox
    /// with 500, so the mailbox asks for less from the start.
    func test_mailbox_neverAsksBeyondItsOwnCeiling() async {
        MockURLProtocol.handler = Self.routerAcceptingEverything()
        let client = Self.makeClient()
        let sizeForCollections = await client.pageSize()
        let service = self.makeService(repository: CollectingMessageRepository(), client: client)

        _ = await service.syncAggregated(orgId: Self.orgId)

        XCTAssertGreaterThan(sizeForCollections, 30, "the organisation itself asks for more")
        XCTAssertEqual(Set(Self.pageLimits()), ["30"], "the mailbox stays below that")
    }

    /// A page the server cannot assemble arrives as 500, not as a refusal.
    func test_serverErrorAlsoLowersThePageSize() async {
        let client = Self.makeClient()
        let serverError = JsonApiError(status: 500, code: "internal", title: "Internal Server Error")

        let lowered = await client.demotePageSize(after: serverError)

        XCTAssertTrue(lowered, "a page too heavy to assemble must not break the route forever")
        let current = await client.pageSize()
        XCTAssertEqual(current, 30)
    }

    private static let filterRefuserOrgId = "org-filter-refuser"
    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    /// Refuses only while `filter[updated_since]` is on the query, and says
    /// so in the payload – exactly as Stud.IP does on the mailbox routes.
    private static func routerRefusingTheFilterOnly() -> @Sendable (URLRequest) -> (HTTPURLResponse, Data) {
        { request in
            let url = request.url!
            if url.path.hasSuffix("/users/me") {
                return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(self.usersMeJson.utf8))
            }
            let query = url.query ?? ""
            if query.contains("updated_since") {
                return (
                    MockURLProtocol.jsonApiResponse(url: url, status: 400),
                    Data(#"{"errors":[{"status":"400","title":"unknown filter[updated_since]"}]}"#.utf8)
                )
            }
            return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(self.mailboxJson(for: url).utf8))
        }
    }

    func test_filterRejection_doesNotLowerThePageSizeForTheOrganisation() async {
        // Some sites answer the mailbox routes like this: the payload names
        // the filter, not the page size. Blaming page[limit] would page the
        // file sync in steps of 30 for the rest of the session.
        MockURLProtocol.handler = Self.routerRejectingTheFilter()
        let client = JsonApiClient(
            baseURL: Self.baseURL,
            tokenProvider: { "test-token" },
            session: MockURLProtocol.makeSession()
        )
        let before = await client.pageSize()

        let error = JsonApiError(
            status: 400,
            code: "bad_request",
            title: "Unknown filter",
            detail: "filter[updated_since] is not supported here"
        )
        let lowered = await client.demotePageSize(after: error)

        XCTAssertFalse(lowered, "a self-identifying filter rejection is not a page-size refusal")
        let after = await client.pageSize()
        XCTAssertEqual(after, before, "the organisation keeps the larger page size")
    }

    private static func routerRejectingTheFilter() -> @Sendable (URLRequest) -> (HTTPURLResponse, Data) {
        { request in
            let url = request.url!
            return (
                MockURLProtocol.jsonApiResponse(url: url, status: 400),
                Data(#"{"errors":[{"status":"400","title":"filter[updated_since] is not supported"}]}"#.utf8)
            )
        }
    }

    /// The query strings that went out.
    private static func sentQueries() -> [String] {
        MockURLProtocol.recordedRequests.compactMap { $0.url?.query }
    }

    /// The `page[limit]` values that went out, in order.
    private static func pageLimits() -> [String] {
        MockURLProtocol.recordedRequests.compactMap { request in
            guard let url = request.url,
                  let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            else { return nil }
            return items.first { $0.name == "page[limit]" }?.value
        }
    }

    private static func routerRefusingLargePages() -> @Sendable (URLRequest) -> (HTTPURLResponse, Data) {
        { request in
            let url = request.url!
            if url.path.hasSuffix("/users/me") {
                return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(self.usersMeJson.utf8))
            }
            let limit = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "page[limit]" }?.value
            if limit != "30" {
                return (
                    MockURLProtocol.jsonApiResponse(url: url, status: 400),
                    Data(#"{"errors":[{"status":"400","title":"page[limit] not served"}]}"#.utf8)
                )
            }
            return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(self.mailboxJson(for: url).utf8))
        }
    }

    private static func routerAcceptingEverything() -> @Sendable (URLRequest) -> (HTTPURLResponse, Data) {
        { request in
            let url = request.url!
            if url.path.hasSuffix("/users/me") {
                return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(self.usersMeJson.utf8))
            }
            return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(self.mailboxJson(for: url).utf8))
        }
    }

    /// One message in the inbox, an empty outbox.
    private static func mailboxJson(for url: URL) -> String {
        guard url.path.contains("/inbox") else { return #"{"data":[]}"# }
        return #"""
        {
          "data": [
            {
              "type": "messages",
              "id": "m-1",
              "attributes": {
                "subject": "Hallo",
                "message": "<p>Text</p>",
                "is-read": false,
                "mkdate": "2026-05-10T10:00:00Z"
              }
            }
          ]
        }
        """#
    }

    private static let usersMeJson = #"{"data":{"type":"users","id":"u-1","attributes":{"username":"u"}}}"#

    /// One client for the whole service, as `JsonApiClientFactory` hands it
    /// out in the app: the negotiated page size lives on the client, so a
    /// provider that built a fresh one per call would forget the answer.
    private static func makeClient() -> JsonApiClient {
        JsonApiClient(
            baseURL: self.baseURL,
            tokenProvider: { "test-token" },
            session: MockURLProtocol.makeSession()
        )
    }

    private func makeService(
        repository: CollectingMessageRepository,
        priorSync: SyncOperation? = nil,
        client: JsonApiClient? = nil
    ) -> MessageSyncService {
        let client = client ?? Self.makeClient()
        return MessageSyncService(
            clientProvider: { _ in client },
            repository: repository,
            syncOperationRepository: priorSync.map { StoredSyncOperationRepository(operation: $0) },
            now: { Self.now }
        )
    }
}

/// Collects what the sync stores; the existing in-memory double lives in
/// another test file and stays private to it.
private actor CollectingMessageRepository: MessageRepository {
    private var messages: [String: Message] = [:]

    func upsert(_ message: Message) async throws {
        self.messages[message.id] = message
    }

    func upsertAll(_ messages: [Message]) async throws {
        for message in messages {
            self.messages[message.id] = message
        }
    }

    func reconcileAll(_ messages: [Message], orgId _: String) async throws {
        self.messages = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, $0) })
    }

    func find(id: String, orgId _: String) async throws -> Message? {
        self.messages[id]
    }

    func all(forOrgId _: String) async throws -> [Message] {
        self.messages.values.sorted { $0.mkdate > $1.mkdate }
    }

    func setRead(_: Bool, forId _: String, orgId _: String) async throws {}
    func deleteAll(forOrgId _: String) async throws {
        self.messages.removeAll()
    }
}

/// Hands out one prior run so the service sends `filter[updated_since]`.
private actor StoredSyncOperationRepository: SyncOperationRepository {
    private var operation: SyncOperation

    init(operation: SyncOperation) {
        self.operation = operation
    }

    func find(orgId _: String, resource _: SyncResource) async throws -> SyncOperation? {
        self.operation
    }

    func all(forOrgId _: String) async throws -> [SyncOperation] {
        [self.operation]
    }

    func upsert(_ operation: SyncOperation) async throws {
        self.operation = operation
    }

    func deleteAll(forOrgId _: String) async throws {}
}
