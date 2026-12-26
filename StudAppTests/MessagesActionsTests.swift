//
//  MessagesActionsTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Which actions the mailbox offers for which messages.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class MessagesActionsTests: XCTestCase {
    private func message(_ id: String, sender: String?, isRead: Bool) -> Message {
        Message(
            id: id, orgId: "org", subject: id, bodyHtml: "", bodyPlain: "", senderId: sender, isRead: isRead,
            mkdate: Date(timeIntervalSince1970: 0), chdate: Date(timeIntervalSince1970: 0)
        )
    }

    private func makeViewModel(_ filter: MessageFilter) -> MessagesViewModel {
        MessagesViewModel(
            initialState: .loaded([
                self.message("unread", sender: "u-2", isRead: false),
                self.message("read", sender: "u-2", isRead: true),
                self.message("sent", sender: "me", isRead: false)
            ]),
            currentUserId: "me",
            selectedFilter: filter
        )
    }

    func test_markAsRead_isOfferedOnlyWhereItChangesSomething() {
        XCTAssertTrue(self.makeViewModel(.inbox).canMarkAsRead(ids: []))
        XCTAssertTrue(self.makeViewModel(.inbox).canMarkAsRead(ids: ["unread", "read"]))
        XCTAssertFalse(self.makeViewModel(.inbox).canMarkAsRead(ids: ["read"]))
        XCTAssertFalse(self.makeViewModel(.sent).canMarkAsRead(ids: []))
        XCTAssertFalse(self.makeViewModel(.sent).canMarkAsRead(ids: ["sent"]))
    }

    /// The search narrows what "mark as read" touches, also for messages
    /// selected before it.
    func test_markAsRead_leavesMessagesOutsideTheSearchAlone() {
        let viewModel = self.makeViewModel(.inbox)
        viewModel.searchText = "read"
        XCTAssertEqual(viewModel.visibleMessages.map(\.id), ["unread", "read"])
        XCTAssertTrue(viewModel.canMarkAsRead(ids: []))

        viewModel.searchText = "nothing like it"
        XCTAssertEqual(viewModel.visibleMessages, [])
        XCTAssertFalse(viewModel.canMarkAsRead(ids: []))
        XCTAssertFalse(viewModel.canMarkAsRead(ids: ["unread"]))
    }

    // MARK: - Read state

    /// Refused messages turn unread again and the user hears about it.
    func test_bulk_refusedMessages_areUnreadAgainAndCounted() async throws {
        let (viewModel, repository) = try await self.storedViewModel(["a", "b"])
        CannedServer.respond { request in
            CannedServer.text(request).hasSuffix("messages/a") ? .init(status: 500) : .init(json: Self.answer("b"))
        }

        await viewModel.bulkMarkAsRead()

        XCTAssertEqual(viewModel.bulkFailedCount, 1)
        XCTAssertEqual(viewModel.visibleMessages.filter { $0.isRead == false }.map(\.id), ["a"])
        let stored = try await repository.all(forOrgId: "org")
        XCTAssertEqual(stored.filter { $0.isRead == false }.map(\.id), ["a"])
    }

    /// The sync asked before the server had the read mark.
    func test_openedMessage_staysReadWhileTheServerStillSaysUnread() async throws {
        let (viewModel, repository) = try await self.storedViewModel(["a"])
        CannedServer.respond { _ in .init(json: Self.answer("a")) }
        await viewModel.markAsRead(viewModel.visibleMessages[0])
        // What such a sync leaves behind.
        try await repository.setRead(false, forId: "a", orgId: "org")

        await viewModel.load()

        XCTAssertEqual(viewModel.visibleMessages.map(\.isRead), [true])
        let stored = try await repository.all(forOrgId: "org")
        XCTAssertEqual(stored.map(\.isRead), [true])
    }

    private nonisolated static func answer(_ id: String) -> String {
        #"{"data":{"type":"messages","id":"\#(id)","attributes":{"subject":"S","message":"","is-read":true,"mkdate":"2026-10-22T14:37:24+02:00"}}}"#
    }

    private func storedViewModel(_ ids: [String]) async throws -> (MessagesViewModel, CoreDataMessageRepository) {
        CannedServer.reset()
        let repository = CoreDataMessageRepository(controller: PersistenceController(inMemory: true))
        try await repository.upsertAll(ids.map { self.message($0, sender: "u-2", isRead: false) })
        let viewModel = MessagesViewModel(
            repository: repository,
            jsonApiClientFactory: CannedClientFactory.make(orgId: "org"),
            sessionStateRepository: StubSession(orgId: "org"),
            messageSyncService: MessageSyncService(
                clientProvider: { _ in throw URLError(.timedOut) },
                repository: repository
            )
        )
        await viewModel.load()
        viewModel.selectedFilter = .inbox
        return (viewModel, repository)
    }

    func test_reply_isNotOfferedForOwnOrSystemMessages() {
        let viewModel = self.makeViewModel(.inbox)
        XCTAssertTrue(viewModel.canReply(to: self.message("a", sender: "u-2", isRead: true)))
        XCTAssertFalse(viewModel.canReply(to: self.message("b", sender: "me", isRead: true)))
        XCTAssertFalse(viewModel.canReply(to: self.message("c", sender: nil, isRead: true)))
    }
}
