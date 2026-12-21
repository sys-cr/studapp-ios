//
// MessageRepository.swift
// StudIpCore / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Persistence contract for Stud.IP messages.
//
// Platform-neutral protocol. The implementation lives in `StudIpPlatform`
// (`CoreDataMessageRepository`). Tenant isolation is systemic via the
// `orgId` filter in every lookup method.
//

import Foundation

/// CRUD + tenant isolation for Message records.
///
/// Key: `(id, orgId)` – see Message.
public protocol MessageRepository: Actor {
    /// Inserts a single message or replaces the existing `(id, orgId)`
    /// pair.
    func upsert(_ message: Message) async throws

    /// Bulk variant for full page loads.
    func upsertAll(_ messages: [Message]) async throws

    /// Upserts `messages` and deletes every other row of `orgId` in one
    /// transaction. Only for a complete full fetch – rows missing from it
    /// were deleted on the server.
    func reconcileAll(_ messages: [Message], orgId: String) async throws

    /// Finds a single message.
    func find(id: String, orgId: String) async throws -> Message?

    /// All messages of an organization, sorted by `mkdate` descending
    /// (newest first – typical inbox ordering).
    func all(forOrgId orgId: String) async throws -> [Message]

    /// Sets the `isRead` flag on a single message. Idempotent – repeated
    /// calls with the same value are no-ops.
    func setRead(_ value: Bool, forId id: String, orgId: String) async throws

    /// Tenant cleanup on logout / GDPR data-deletion trigger.
    func deleteAll(forOrgId orgId: String) async throws
}
