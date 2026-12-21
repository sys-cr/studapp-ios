//
// FileRefRepository.swift
// StudIpCore / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Persistence contract for Stud.IP file references.
//
// Platform-neutral protocol. The implementation lives in `StudIpPlatform`
// (`CoreDataFileRefRepository`). Tenant isolation is systemic via `orgId`.
//

import Foundation

/// CRUD + tenant isolation for FileRef records.
///
/// Key: `(id, orgId)`.
public protocol FileRefRepository: Actor {
    /// Inserts a single FileRef or replaces the existing `(id, orgId)`
    /// pair (idempotent).
    func upsert(_ fileRef: FileRef) async throws

    /// Bulk variant for full page loads.
    func upsertAll(_ fileRefs: [FileRef]) async throws

    /// Finds a single FileRef.
    func find(id: String, orgId: String) async throws -> FileRef?

    /// Returns all FileRefs of a given folder, sorted alphabetically
    /// by `name`.
    func forFolder(_ folderId: String, orgId: String) async throws -> [FileRef]

    /// Updates the local `lastOpenedAt` stamp on the FileRef.
    /// Typically called by the FileDownloadService after a successful
    /// download, so the "Recently opened" section of the recent-files
    /// overview carries the real usage signal.
    /// No-op if the record is no longer in the cache.
    func markOpened(id: String, orgId: String) async throws

    /// Returns the most-recently-opened FileRefs (by `lastOpenedAt desc`).
    /// Records without `lastOpenedAt` are filtered out. `limit` caps the
    /// count (for section preview and full list at once).
    func recentlyOpened(orgId: String, limit: Int) async throws -> [FileRef]

    /// Returns the most-recently-provided FileRefs from courses (by
    /// `mkdate desc`, with no local tracking – purely a server signal).
    /// Does not filter by range type – the caller can post-filter as needed.
    func recentlyProvided(orgId: String, limit: Int) async throws -> [FileRef]

    /// Returns the FileRefs whose `ownerId` matches the given user,
    /// sorted by `mkdate desc`.
    func uploadedByMe(userId: String, orgId: String, limit: Int) async throws -> [FileRef]

    /// Returns the FileRefs that live in the user's personal area
    /// (folders with `rangeType == "users"` and `rangeId == userId`),
    /// sorted by `mkdate desc`. Feeds the "From my personal area"
    /// section in the recent-files overview.
    func personalFiles(userId: String, orgId: String, limit: Int) async throws -> [FileRef]

    /// Tenant cleanup on logout / GDPR data-deletion trigger.
    func deleteAll(forOrgId orgId: String) async throws

    /// Sync helper: deletes all FileRefs in `folderId` whose `id` is not
    /// in `keepingIds` (orphan cleanup).
    ///
    /// Called after an `upsertAll(...)` with the current server state,
    /// so records that Stud.IP has since deleted also disappear locally –
    /// otherwise they would keep showing up in "Recently opened" /
    /// "Recently provided" / folder lists (server authority).
    ///
    /// - Note: Executed atomically in one Core Data `perform` block;
    ///   no set arithmetic outside the repo.
    func pruneFolder(
        _ folderId: String,
        orgId: String,
        keepingIds: Set<String>
    ) async throws
}
