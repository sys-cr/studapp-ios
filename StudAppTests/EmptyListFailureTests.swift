//
//  EmptyListFailureTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  An empty cache after a failed sync is an error with a retry, not "no
//  messages" or "no events"; after an answered sync it is an empty list.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class EmptyListFailureTests: XCTestCase {
    private static let orgId = "empty-list.example"
    private var controller: PersistenceController!

    override func setUp() async throws {
        try await super.setUp()
        MailboxServer.isOffline = false
        self.controller = PersistenceController(inMemory: true)
    }

    override func tearDown() async throws {
        WidgetAppGroupWriter.clear()
        try await super.tearDown()
    }

    func test_messages_failedSync_showsErrorUntilARetrySucceeds() async throws {
        let repository = CoreDataMessageRepository(controller: self.controller)
        let sessions = try await self.signedInSessions()
        let viewModel = MessagesViewModel(
            repository: repository,
            jsonApiClientFactory: AppDependencies.makeDefault().jsonApiClientFactory,
            sessionStateRepository: sessions,
            messageSyncService: MessageSyncService(
                clientProvider: { _ in MailboxServer.client() }, repository: repository
            )
        )

        MailboxServer.isOffline = true
        await viewModel.load()
        XCTAssertEqual(viewModel.viewState, .error("feat.messages.error.network"))

        MailboxServer.isOffline = false
        await viewModel.load()
        XCTAssertEqual(viewModel.viewState, .loaded([]))
    }

    /// Offline, the own id comes from the stored profile, so own messages
    /// stay in "sent" and are not taken for somebody else's.
    func test_messages_offline_knowOwnMessagesFromTheStoredProfile() async throws {
        let repository = CoreDataMessageRepository(controller: self.controller)
        let profiles = CoreDataUserProfileRepository(controller: self.controller)
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        try await repository.upsertAll(["me", "u-other"].map { (sender: String) in
            Message(
                id: "from-\(sender)", orgId: Self.orgId, subject: "S", bodyHtml: "", bodyPlain: "",
                senderId: sender, isRead: false, mkdate: date, chdate: date
            )
        })
        try await profiles.upsert(UserProfile(
            id: "me", orgId: Self.orgId, username: "u", formattedName: "Test Autor",
            givenName: "Test", familyName: "Autor", role: .autor
        ))
        let viewModel = try await MessagesViewModel(
            repository: repository,
            jsonApiClientFactory: AppDependencies.makeDefault().jsonApiClientFactory,
            sessionStateRepository: self.signedInSessions(),
            messageSyncService: MessageSyncService(
                clientProvider: { _ in MailboxServer.client() }, repository: repository
            ),
            userProfileRepository: profiles
        )
        MailboxServer.isOffline = true
        await viewModel.load()

        XCTAssertEqual(viewModel.unreadInboxCount, 1)
        viewModel.selectedFilter = .sent
        XCTAssertEqual(viewModel.visibleMessages.map(\.id), ["from-me"])
    }

    func test_events_failedSync_showsErrorUntilARetrySucceeds() async throws {
        let viewModel = try await self.makeEventsViewModel()

        MailboxServer.isOffline = true
        await viewModel.load()
        XCTAssertEqual(viewModel.viewState, .error("feat.events.error.network"))

        MailboxServer.isOffline = false
        await viewModel.load()
        XCTAssertEqual(viewModel.viewState, .loaded([]))
    }

    /// The list hands the widget the course's colour along with the event.
    func test_events_load_publishesTheCourseColour() async throws {
        let viewModel = try await self.makeEventsViewModel()
        let start = Date().addingTimeInterval(3_600)
        try await CoreDataEventRepository(controller: self.controller).upsertAll([Event(
            id: "e-1", orgId: Self.orgId, courseId: "c-1", title: "Analysis",
            start: start, end: start.addingTimeInterval(5_400), mkdate: start, chdate: start
        )])
        try await CoreDataCourseRepository(controller: self.controller).upsert(
            Course(id: "c-1", orgId: Self.orgId, title: "Analysis", colorGroup: 5)
        )
        WidgetAppGroupWriter.clear()

        // Offline, so the cached event stays.
        MailboxServer.isOffline = true
        await viewModel.load()

        XCTAssertEqual(WidgetSharedStore.loadNextEvents().map(\.colorGroup), [5])
    }

    private func makeEventsViewModel() async throws -> EventsViewModel {
        let repository = CoreDataEventRepository(controller: self.controller)
        return try await EventsViewModel(
            repository: repository,
            eventSyncService: EventSyncService(
                clientProvider: { _ in MailboxServer.client() }, repository: repository
            ),
            sessionStateRepository: self.signedInSessions(),
            courseRepository: CoreDataCourseRepository(controller: self.controller)
        )
    }

    private func signedInSessions() async throws -> CoreDataSessionStateRepository {
        let sessions = CoreDataSessionStateRepository(controller: self.controller)
        let now = Date()
        try await sessions.save(SessionState(
            orgId: Self.orgId, subClaim: "u-1", loggedInAt: now, lastForegroundAt: now, orgSnapshot: Data()
        ))
        return sessions
    }
}

/// Knows the signed-in user and answers every collection empty.
private final class MailboxServer: URLProtocol {
    nonisolated(unsafe) static var isOffline = false

    static func client() -> JsonApiClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MailboxServer.self]
        return JsonApiClient(
            baseURL: URL(string: "https://empty-list.example/jsonapi.php/v1/")!,
            tokenProvider: { "test-token" },
            session: URLSession(configuration: configuration)
        )
    }

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard Self.isOffline == false, let url = self.request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: 200,
                  httpVersion: nil,
                  headerFields: ["Content-Type": "application/vnd.api+json"]
              )
        else {
            self.client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let body = url.path.hasSuffix("/users/me")
            ? #"{"data":{"type":"users","id":"u-1","attributes":{"username":"u"}}}"#
            : #"{"data":[]}"#
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: Data(body.utf8))
        self.client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
