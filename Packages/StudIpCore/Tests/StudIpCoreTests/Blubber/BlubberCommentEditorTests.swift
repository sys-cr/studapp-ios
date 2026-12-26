// BlubberCommentEditorTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Optimistic edit/delete of own comments with rollback on failure.

@testable import StudIpCore
import XCTest

final class BlubberCommentEditorTests: StudIpTestCase {
    private typealias F = BlubberFixtures
    private let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private var comments: InMemoryBlubberCommentRepository!
    private var editor: BlubberCommentEditor!
    private var epoch: SessionEpoch!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
        self.comments = InMemoryBlubberCommentRepository()
        self.epoch = SessionEpoch()
        let base = self.baseURL
        self.editor = BlubberCommentEditor(
            clientProvider: { _ in JsonApiClient(
                baseURL: base,
                tokenProvider: { "tok" },
                session: MockURLProtocol.makeSession()
            ) },
            commentRepository: self.comments,
            now: { F.now },
            sessionEpoch: self.epoch
        )
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func noContent() {
        MockURLProtocol.handler = { req in (MockURLProtocol.jsonApiResponse(url: req.url!, status: 204), Data()) }
    }

    private func rejected() {
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 403),
                Data(#"{"errors":[{"status":"403","title":"Forbidden"}]}"#.utf8)
            )
        }
    }

    func test_edit_patchesAndKeepsTheNewText() async throws {
        let original = F.comment("c1", mkdate: F.at(600), author: F.me, body: "alt")
        try await self.comments.upsertAll([original])
        self.noContent()

        try await self.editor.edit(original, content: "neu <b>")

        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(request.httpMethod, "PATCH")
        XCTAssertTrue(request.url?.path.hasSuffix("blubber-comments/c1") == true)
        let stored = try await self.comments.all(threadId: F.threadId, orgId: F.orgId)
        XCTAssertEqual(stored.first?.bodyPlain, "neu <b>")
        XCTAssertEqual(stored.first?.bodyHtml, "neu &lt;b&gt;")
        XCTAssertEqual(stored.first?.chdate, F.now)
        XCTAssertEqual(stored.first?.mkdate, F.at(600), "the timeline key never moves")
    }

    func test_edit_rejected_restoresTheOldText() async throws {
        let original = F.comment("c1", mkdate: F.at(600), author: F.me, body: "alt")
        try await self.comments.upsertAll([original])
        self.rejected()

        do {
            try await self.editor.edit(original, content: "neu")
            XCTFail("expected a failure")
        } catch let failure as BlubberCommentEditor.Failure {
            XCTAssertEqual(failure.status, 403)
        }
        let stored = try await self.comments.all(threadId: F.threadId, orgId: F.orgId)
        XCTAssertEqual(stored.first, original)
    }

    func test_delete_removesLocallyAndOnTheServer() async throws {
        let original = F.comment("c1", mkdate: F.at(600), author: F.me)
        try await self.comments.upsertAll([original])
        self.noContent()

        try await self.editor.delete(original)

        XCTAssertEqual(MockURLProtocol.recordedRequests.first?.httpMethod, "DELETE")
        let count = try await self.comments.count(threadId: F.threadId, orgId: F.orgId)
        XCTAssertEqual(count, 0)
    }

    func test_delete_rejected_bringsTheCommentBack() async throws {
        let original = F.comment("c1", mkdate: F.at(600), author: F.me)
        try await self.comments.upsertAll([original])
        self.rejected()

        do {
            try await self.editor.delete(original)
            XCTFail("a refused delete must throw")
        } catch {}
        let stored = try await self.comments.all(threadId: F.threadId, orgId: F.orgId)
        XCTAssertEqual(stored, [original])
    }

    /// Deleted in the browser in the meantime: that is what was asked for.
    func test_delete_ofACommentAlreadyGone_isDone() async throws {
        for status in [404, 410] {
            let original = F.comment("c1", mkdate: F.at(600), author: F.me)
            try await self.comments.upsertAll([original])
            MockURLProtocol.handler = { req in
                (MockURLProtocol.jsonApiResponse(url: req.url!, status: status), Data())
            }

            try await self.editor.delete(original)

            let count = try await self.comments.count(threadId: F.threadId, orgId: F.orgId)
            XCTAssertEqual(count, 0, "\(status)")
        }
    }

    /// A request that fails after the sign-out must not put the previous
    /// account's comment back behind the wipe.
    func test_editAndDelete_failingAfterLogout_restoreNothing() async throws {
        let original = F.comment("c1", mkdate: F.at(600), author: F.me, body: "alt")
        let comments = try XCTUnwrap(self.comments)
        let epoch = try XCTUnwrap(self.epoch)
        MockURLProtocol.handler = { req in
            epoch.advance()
            return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 403), Data())
        }

        try await comments.upsertAll([original])
        try? await self.editor.edit(original, content: "neu")
        let afterEdit = try await comments.all(threadId: F.threadId, orgId: F.orgId)
        XCTAssertEqual(afterEdit.map(\.bodyPlain), ["neu"], "the rollback must not write")

        try? await self.editor.delete(original)
        let afterDelete = try await comments.all(threadId: F.threadId, orgId: F.orgId)
        XCTAssertTrue(afterDelete.isEmpty)
    }
}
