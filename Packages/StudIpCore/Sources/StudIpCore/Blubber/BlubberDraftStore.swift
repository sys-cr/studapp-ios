//
// BlubberDraftStore.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Where the one unfinished private chat of each organisation is kept, so an
// attempt can continue after the form was closed or the app was quit.
//

/// Keeps the unfinished private chat of each organisation.
public protocol BlubberDraftStore: Sendable {
    /// The unfinished chat of `orgId`; `nil` when there is none.
    func load(forOrgId orgId: String) -> BlubberPrivateChatDraft?

    /// Replaces the unfinished chat of `orgId`; `nil` forgets it. Throws when
    /// the chat could not be stored, so nobody relies on a step that is not
    /// noted anywhere.
    func save(_ draft: BlubberPrivateChatDraft?, forOrgId orgId: String) throws
}
