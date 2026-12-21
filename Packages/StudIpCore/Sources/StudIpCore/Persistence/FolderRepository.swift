//
// FolderRepository.swift
// StudIpCore / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Persistence contract for Stud.IP folders.
//
// Platform-neutral protocol. The implementation lives in `StudIpPlatform`
// (`CoreDataFolderRepository`). Tenant isolation is systemic via `orgId`.
//

import Foundation

/// CRUD + tenant isolation for Folder records.
///
/// Key: `(id, orgId)`.
public protocol FolderRepository: Actor {
    /// Inserts a single folder or replaces the existing `(id, orgId)`
    /// pair (idempotent).
    func upsert(_ folder: Folder) async throws

    /// Bulk variant for full page loads.
    func upsertAll(_ folders: [Folder]) async throws

    /// Finds a single folder.
    func find(id: String, orgId: String) async throws -> Folder?

    /// Returns the sub-folders of a parent folder.
    func children(ofParent parentId: String, orgId: String) async throws -> [Folder]

    /// Returns the root folders of a range (e.g. a course) – i.e. those
    /// whose `rangeId` matches and whose `parentId == nil`.
    func roots(forRangeId rangeId: String, orgId: String) async throws -> [Folder]

    /// Tenant cleanup on logout / GDPR data-deletion trigger.
    func deleteAll(forOrgId orgId: String) async throws

    /// Sync helper: deletes every folder of the range (a course) whose `id`
    /// is not in `keepingIds` and returns the ids it deleted, so the caller
    /// can drop their FileRefs too. Folders deleted on the server would
    /// otherwise stay in the tree forever – the per-folder FileRef prune
    /// only reaches folders the server still lists.
    func pruneRange(
        _ rangeId: String,
        orgId: String,
        keepingIds: Set<String>
    ) async throws -> Set<String>
}
