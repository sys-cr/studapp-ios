//
//  SyncOperationRepository.swift
//  StudIpCore / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Repository contract for delta-sync tracking.
//

import Foundation

/// Persistence contract for SyncOperation records.
///
/// Key: `(orgId, resource)` – for each combination there is at most
/// **one** record. On logout / GDPR deletion, all records of an org
/// are deleted (tenant isolation).
public protocol SyncOperationRepository: Actor {
    /// Reads the sync state of an (org x resource) combination.
    /// - Returns: `nil` if this combo has never been synced (initial sync needed).
    func find(orgId: String, resource: SyncResource) async throws -> SyncOperation?

    /// Returns all sync records of an org, sorted by `resource.rawValue`
    /// for deterministic ordering.
    func all(forOrgId orgId: String) async throws -> [SyncOperation]

    /// Inserts or updates a sync record. Upsert semantics.
    func upsert(_ operation: SyncOperation) async throws

    /// Deletes all sync records of an org (e.g. on logout).
    func deleteAll(forOrgId orgId: String) async throws
}
