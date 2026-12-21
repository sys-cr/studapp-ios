//
//  MessageBulkSelectorTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for the pure selector that drives the inbox bulk
//  "mark as read" flow. Server-PATCH machinery lives in the iOS
//  view-model; here we lock down the selection rules.
//

@testable import StudIpCore
import XCTest

final class MessageBulkSelectorTests: StudIpTestCase {
    // MARK: - Fixture

    private static let orgId = "dev"
    private static let me = "u-me"
    private static let peer = "u-peer"

    private static func msg(
        _ id: String,
        isRead: Bool,
        senderId: String? = peer
    ) -> Message {
        Message(
            id: id,
            orgId: self.orgId,
            subject: "subject-\(id)",
            bodyHtml: "",
            bodyPlain: "",
            senderId: senderId,
            isRead: isRead,
            mkdate: Date(),
            chdate: Date()
        )
    }

    // MARK: - Rules

    func test_targets_dropsAlreadyReadMessages() {
        let input = [
            Self.msg("m1", isRead: true),
            Self.msg("m2", isRead: false),
            Self.msg("m3", isRead: true)
        ]
        let targets = MessageBulkSelector.targetsForBulkMarkAsRead(
            messages: input,
            currentUserId: Self.me
        )
        XCTAssertEqual(targets.map(\.id), ["m2"])
    }

    func test_targets_dropsOwnSentMessages() {
        let input = [
            Self.msg("m1", isRead: false, senderId: Self.me),
            Self.msg("m2", isRead: false, senderId: Self.peer),
            Self.msg("m3", isRead: false, senderId: Self.me)
        ]
        let targets = MessageBulkSelector.targetsForBulkMarkAsRead(
            messages: input,
            currentUserId: Self.me
        )
        XCTAssertEqual(targets.map(\.id), ["m2"])
    }

    func test_targets_preservesInputOrder() {
        let input = [
            Self.msg("m3", isRead: false),
            Self.msg("m1", isRead: false),
            Self.msg("m2", isRead: false)
        ]
        let targets = MessageBulkSelector.targetsForBulkMarkAsRead(
            messages: input,
            currentUserId: Self.me
        )
        XCTAssertEqual(targets.map(\.id), ["m3", "m1", "m2"])
    }

    func test_targets_nilCurrentUser_keepsUnreadPeerMessages() {
        // No me-id resolved yet → over-shoot rather than silently drop.
        // Peer-sent unread items still pass; own messages cannot be
        // identified, so they would also pass – acceptable defensive
        // default.
        let input = [
            Self.msg("m1", isRead: false, senderId: Self.peer),
            Self.msg("m2", isRead: true, senderId: Self.peer),
            Self.msg("m3", isRead: false, senderId: nil)
        ]
        let targets = MessageBulkSelector.targetsForBulkMarkAsRead(
            messages: input,
            currentUserId: nil
        )
        XCTAssertEqual(targets.map(\.id), ["m1", "m3"])
    }

    func test_targets_emptyInput_returnsEmpty() {
        let targets = MessageBulkSelector.targetsForBulkMarkAsRead(
            messages: [],
            currentUserId: Self.me
        )
        XCTAssertTrue(targets.isEmpty)
    }
}
