//
//  UserDefaultsBlubberDraftStore.swift
//  StudIpPlatform / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The unfinished private chat of one organisation, next to the open
//  enrolments: one short text and the people it is for. Account data, so the
//  key carries the org id and the sign-out removes it with the other
//  per-tenant keys (`DeviceTraces`).
//

import Foundation
import StudIpCore

/// ``BlubberDraftStore`` in `UserDefaults`.
///
/// `@unchecked Sendable`: `UserDefaults` is thread-safe but not annotated.
public final class UserDefaultsBlubberDraftStore: BlubberDraftStore, @unchecked Sendable {
    /// Prefix of the per-organisation key; the org id follows it.
    public static let keyPrefix = "feat.blubber.unfinished_chat.v1."

    private let defaults: UserDefaults

    /// Creates the store on the given defaults.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// A draft this version cannot read any more counts as none.
    public func load(forOrgId orgId: String) -> BlubberPrivateChatDraft? {
        guard let data = self.defaults.data(forKey: Self.keyPrefix + orgId) else { return nil }
        return try? JSONDecoder().decode(BlubberPrivateChatDraft.self, from: data)
    }

    /// Replaces the unfinished chat; `nil` removes the key.
    public func save(_ draft: BlubberPrivateChatDraft?, forOrgId orgId: String) {
        let data = draft.flatMap { try? JSONEncoder().encode($0) }
        self.defaults.set(data, forKey: Self.keyPrefix + orgId)
    }
}
