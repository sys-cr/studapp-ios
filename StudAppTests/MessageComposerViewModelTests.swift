//
//  MessageComposerViewModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Recipients of a message: the name lookup of a reply leaves other
//  recipients alone, and a failed search is not "no matches".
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

    private func waitUntilIdle(_ viewModel: MessageComposerViewModel) async {
        for _ in 0 ..< 500 where viewModel.searchInProgress {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertFalse(viewModel.searchInProgress)
    }

    private func reply(_ search: StubUserSearch) -> MessageComposerViewModel {
        MessageComposerViewModel(
            factory: CannedClientFactory.make(orgId: "org"),
            sessionRepository: StubSession(orgId: "org"),
            userSearchRepository: search,
            replyContext: MessageReplyContext(originalSubject: "Klausur", senderId: "sender")
        )
    }
}
