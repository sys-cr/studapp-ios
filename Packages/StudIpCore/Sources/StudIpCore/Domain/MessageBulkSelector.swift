//
//  MessageBulkSelector.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Pure selector for the bulk "mark as read" flow on the inbox.
//
//  Lives in StudIpCore so the rule "which messages actually get a
//  PATCH" is platform-neutral and unit-testable without touching the
//  iOS view-model machinery.
//

import Foundation

/// Pure selector for the bulk "mark as read" flow on the inbox.
public enum MessageBulkSelector {
    /// Filters the input list down to the messages that actually need a
    /// server-side `PATCH /messages/{id}` call.
    ///
    /// Rules (mirrors the Stud.IP server semantics):
    /// 1. Already-read messages are dropped – nothing to change.
    /// 2. Own sent messages are dropped – the sender has no unread
    ///    semantics for their own message and the server would 403 the
    ///    PATCH.
    ///
    /// - Parameters:
    ///   - messages: candidate list (typically the user's current
    ///     selection or the visible inbox slice).
    ///   - currentUserId: the signed-in user. `nil` means "user not yet
    ///     resolved" – in that case own-sent messages cannot be filtered
    ///     and all unread messages are returned (defensive over-shoot is
    ///     preferable to a silent drop).
    /// - Returns: the subset that should be PATCHed, in input order.
    public static func targetsForBulkMarkAsRead(
        messages: [Message],
        currentUserId: String?
    ) -> [Message] {
        messages.filter { msg in
            if msg.isRead { return false }
            if let me = currentUserId, msg.senderId == me { return false }
            return true
        }
    }
}
