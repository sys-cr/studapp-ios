//
//  WaitingChatMessagesTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A chat message left on the device goes out without a channel being open,
//  but only in the session it belongs to.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class WaitingChatMessagesTests: XCTestCase {
    private static let orgId = "waiting-chat.example"
    private let deps = AppDependencies.makeDefault()
    private let epoch = SessionEpoch()
    private let outbox = InMemoryOutbox()

    override func setUp() async throws {
        CannedServer.reset()
        CannedServer.respond { _ in .init(status: 500, json: #"{"errors":[{"status":"500"}]}"#) }
    }

    override func tearDown() async throws {
        CannedServer.reset()
        try? await self.deps.sessionStateRepository.clearCurrentSession()
    }

    private func worker() -> BlubberOutboxWorker {
        let client = CannedServer.client()
        return BlubberOutboxWorker(
            clientProvider: { _ in client }, outboxRepository: self.outbox,
            commentRepository: InMemoryComments(), sessionEpoch: self.epoch
        )
    }

    private func shell(features: Set<String>) async throws -> MainTabShellModel {
        let base = try XCTUnwrap(URL(string: "https://\(Self.orgId)/"))
        let organization = Organization(
            id: Self.orgId, title: "Testhochschule", shortTitle: "Test",
            jsonApiBaseUrl: base, oauth2AuthorizeUrl: base, oauth2TokenUrl: base,
            oauth2ClientId: "probe", oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"], studipVersion: "6.0", features: features
        )
        try await self.deps.sessionStateRepository.save(SessionState(
            orgId: Self.orgId, loggedInAt: Date(), lastForegroundAt: Date(),
            orgSnapshot: JSONEncoder().encode(organization)
        ))
        let shell = MainTabShellModel(sessionEpoch: self.epoch)
        await shell.loadSessionState(self.deps)
        return shell
    }

    func test_waitingMessage_goesOutWithoutAnOpenChannel() async throws {
        let worker = self.worker()
        _ = try await worker.enqueue(threadId: "t1", orgId: Self.orgId, authorId: "me", content: "Hallo")

        try await self.shell(features: ["blubber"]).sendWaitingChatMessages(with: worker)

        XCTAssertEqual(CannedServer.requestCount(containing: "POST"), 1)
    }

    func test_afterTheSignOutBegan_nothingGoesOut() async throws {
        let worker = self.worker()
        _ = try await worker.enqueue(threadId: "t1", orgId: Self.orgId, authorId: "me", content: "Hallo")
        let shell = try await self.shell(features: ["blubber"])

        self.epoch.advance()
        await shell.sendWaitingChatMessages(with: worker)

        XCTAssertEqual(CannedServer.requestCount(containing: "POST"), 0)
    }

    func test_siteWithoutChats_isNotAsked() async throws {
        let worker = self.worker()
        _ = try await worker.enqueue(threadId: "t1", orgId: Self.orgId, authorId: "me", content: "Hallo")

        try await self.shell(features: []).sendWaitingChatMessages(with: worker)

        XCTAssertEqual(CannedServer.requestCount(containing: "POST"), 0)
    }
}
