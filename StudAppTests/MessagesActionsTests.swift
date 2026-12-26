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

    func test_reply_isNotOfferedForOwnOrSystemMessages() {
        let viewModel = self.makeViewModel(.inbox)
        XCTAssertTrue(viewModel.canReply(to: self.message("a", sender: "u-2", isRead: true)))
        XCTAssertFalse(viewModel.canReply(to: self.message("b", sender: "me", isRead: true)))
        XCTAssertFalse(viewModel.canReply(to: self.message("c", sender: nil, isRead: true)))
    }
}
