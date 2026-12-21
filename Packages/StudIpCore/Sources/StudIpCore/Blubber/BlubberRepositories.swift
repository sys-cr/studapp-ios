//
// BlubberRepositories.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Storage contracts for Blubber. Implementations live in StudIpPlatform
// (Core Data); the sync engine and the outbox worker only see these.
//
// Key of every row: `(id, orgId)` – tenant isolation is systemic, the
// wipe on logout covers every org-scoped entity.
//

import Foundation

/// Channels of one institution plus the client-local per-channel state.
public protocol BlubberThreadRepository: Actor {
    /// Inserts or updates channels from the server. The client-local
    /// read marker and sync state of an existing row survive the update.
    func upsertAll(_ threads: [BlubberThread]) async throws

    /// Upserts `threads` and deletes every other channel of `orgId` –
    /// only after a complete list fetch.
    func reconcileAll(_ threads: [BlubberThread], orgId: String) async throws

    /// Finds one channel.
    func find(id: String, orgId: String) async throws -> BlubberThread?

    /// All channels of an institution, newest activity first; channels
    /// without any comment come last.
    func all(forOrgId orgId: String) async throws -> [BlubberThread]

    /// The course channel of `courseId`, if the server lists one – the
    /// basis for the Blubber card in the course detail.
    func thread(forCourseId courseId: String, orgId: String) async throws -> BlubberThread?

    /// Stores the newest `mkdate` the user has seen in the channel.
    func setLocalVisitedAt(_ date: Date, forId id: String, orgId: String) async throws

    /// The channel's sync state; `nil` before the first sync.
    func syncState(forId id: String, orgId: String) async throws -> BlubberChannelSyncState?

    /// Persists the channel's sync state.
    func setSyncState(_ state: BlubberChannelSyncState, forId id: String, orgId: String) async throws

    /// Removes one channel, e.g. after the server answered 403/404 for it.
    func delete(id: String, orgId: String) async throws

    /// Tenant cleanup on logout, data deletion and widget removal.
    func deleteAll(forOrgId orgId: String) async throws
}

/// Comments, read in windows so a channel with a five-digit count never
/// materialises as a whole.
public protocol BlubberCommentRepository: Actor {
    /// Inserts or replaces comments.
    func upsertAll(_ comments: [BlubberComment]) async throws

    /// Removes comments the server no longer has.
    func delete(ids: Set<String>, orgId: String) async throws

    /// The newest `limit` comments older than `before` (strict), in
    /// timeline order. `before == nil` starts at the channel's end.
    func window(threadId: String, orgId: String, before: Date?, limit: Int) async throws -> [BlubberComment]

    /// Every stored comment of the channel in timeline order – for the
    /// engine's refresh diff and the retention pass.
    func all(threadId: String, orgId: String) async throws -> [BlubberComment]

    /// Number of stored comments in the channel.
    func count(threadId: String, orgId: String) async throws -> Int

    /// Removes the channel's comments.
    func deleteAll(threadId: String, orgId: String) async throws

    /// Tenant cleanup.
    func deleteAll(forOrgId orgId: String) async throws
}

/// Queued outgoing comments; survive an app restart.
public protocol BlubberOutboxRepository: Actor {
    /// Inserts or replaces an item.
    func save(_ item: BlubberOutboxItem) async throws

    /// Every queued item of an institution, oldest first.
    func all(forOrgId orgId: String) async throws -> [BlubberOutboxItem]

    /// Removes one item, e.g. after delivery.
    func remove(id: String, orgId: String) async throws

    /// Tenant cleanup.
    func deleteAll(forOrgId orgId: String) async throws
}
