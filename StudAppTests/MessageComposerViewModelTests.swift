//
//  MessageComposerViewModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Recipients of a message: the name lookup of a reply leaves other
//  recipients alone, and a failed search is not "no matches". A message whose
//  answer got lost is looked up before it could go out twice.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class MessageComposerViewModelTests: XCTestCase {
    func test_recipientAddedDuringTheNameLookup_stays() async {
        let gate = Gate()
        let entered = Gate()
        let viewModel = self.reply(StubUserSearch(onFind: { id in
            await entered.open()
            await gate.wait()
            return .stub(id)
        }))
        let lookup = Task { await viewModel.prefillReplyRecipient() }
        await entered.wait()

        viewModel.addRecipient(.stub("added"))
        await gate.open()
        await lookup.value

        XCTAssertEqual(viewModel.recipients.map(\.formattedName), ["Name sender", "Name added"])
    }

    func test_recipientRemovedDuringTheNameLookup_doesNotComeBack() async throws {
        let gate = Gate()
        let entered = Gate()
        let viewModel = self.reply(StubUserSearch(onFind: { id in
            await entered.open()
            await gate.wait()
            return .stub(id)
        }))
        let lookup = Task { await viewModel.prefillReplyRecipient() }
        await entered.wait()

        try viewModel.removeRecipient(XCTUnwrap(viewModel.recipients.first))
        await gate.open()
        await lookup.value

        XCTAssertTrue(viewModel.recipients.isEmpty)
    }

    func test_failedSearch_isReportedAsFailed() async {
        let viewModel = self.reply(StubUserSearch(onSearch: { _ in throw URLError(.notConnectedToInternet) }))
        viewModel.searchQuery = "Muster"
        viewModel.searchQueryChanged()
        XCTAssertTrue(viewModel.searchInProgress, "the wait before the request is not \"no matches\"")

        await self.waitUntilIdle(viewModel)

        XCTAssertTrue(viewModel.searchFailed)
    }

    func test_searchWithoutHits_isNotAFailure() async {
        let viewModel = self.reply(StubUserSearch())
        viewModel.searchQuery = "Muster"
        viewModel.searchQueryChanged()

        await self.waitUntilIdle(viewModel)

        XCTAssertFalse(viewModel.searchFailed)
        XCTAssertTrue(viewModel.searchResults.isEmpty)
    }

    func test_lostAnswer_isNoFailureAndNeverSendsTwice() async {
        defer { CannedServer.reset() }
        CannedServer.respond { request in
            let text = CannedServer.text(request)
            if text.hasPrefix("POST") { return CannedServer.Reply(status: 504) }
            if text.hasSuffix("users/me") { return CannedServer.Reply(json: Self.user) }
            return CannedServer.Reply()
        }
        let viewModel = self.reply(StubUserSearch())
        viewModel.body = "Hallo"

        await viewModel.send()

        XCTAssertEqual(viewModel.sendState, .failed("feat.composer.error.unconfirmed"))
        XCTAssertEqual(viewModel.errorTitleKey.key, "feat.composer.error.unconfirmed.title")
        viewModel.dismissError()

        // It turns up in the outbox after all.
        CannedServer.respond { request in
            CannedServer.Reply(json: CannedServer.text(request).hasSuffix("users/me") ? Self.user : Self.outbox)
        }
        await viewModel.send()

        XCTAssertEqual(viewModel.sendState, .sent)
        XCTAssertEqual(CannedServer.requestCount(containing: "POST"), 1)
    }

    func test_replyChip_neverShowsTheRawId() {
        XCTAssertEqual(
            self.reply(StubUserSearch(), senderName: "Lisa Müller").recipients.map(\.formattedName), ["Lisa Müller"]
        )
        XCTAssertNotEqual(self.reply(StubUserSearch()).recipients.map(\.formattedName), ["sender"])
    }

    private nonisolated static let user = """
    {"data":{"type":"users","id":"me","attributes":{"username":"u","formatted-name":"U",
    "family-name":"U","given-name":"U","permission":"autor","email":"u@example.org"}}}
    """
    private nonisolated static let outbox = """
    {"data":[{"type":"messages","id":"late","attributes":{"subject":"Re: Klausur","message":"Hallo",
    "is-read":true,"mkdate":"2026-10-22T14:37:24+02:00"}}]}
    """

    private func waitUntilIdle(_ viewModel: MessageComposerViewModel) async {
        for _ in 0 ..< 500 where viewModel.searchInProgress {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(viewModel.searchInProgress)
    }

    private func reply(_ search: StubUserSearch, senderName: String? = nil) -> MessageComposerViewModel {
        MessageComposerViewModel(
            factory: CannedClientFactory.make(orgId: "org"),
            sessionRepository: StubSession(orgId: "org"),
            userSearchRepository: search,
            replyContext: MessageReplyContext(
                originalSubject: "Klausur", senderId: "sender", senderName: senderName
            )
        )
    }
}
