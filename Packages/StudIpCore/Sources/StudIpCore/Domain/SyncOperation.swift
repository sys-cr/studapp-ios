//
//  SyncOperation.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Delta-sync tracking per JSON:API resource.
//
//  Exactly one record per (org x resource). A successful sync writes a
//  `lastSuccessAt` timestamp; the next sync uses it as
//  `?filter[updated_since]=<ISO8601>` and only fetches deltas.
//
//  The actual sync code (polling / `BGAppRefreshTask`) lives in
//  `StudIpPlatform/Sync` and reads/writes these records via the
//  SyncOperationRepository protocol.
//

import Foundation

/// Which JSON:API resource is being synced.
///
/// Deliberately **string-backed**, so the `SyncOperation` schema in Core
/// Data can accept new resources without requiring a migration – new
/// `SyncResource` cases only mean new records with a new `resource`
/// value, no schema change.
public enum SyncResource: String, Sendable, CaseIterable, Codable {
    case semesters
    case courses
    case news
    case events
    case folders
    case fileRefs = "file-refs"
    case users
    case messages
}

/// Lifecycle status of a SyncOperation.
public enum SyncStatus: String, Sendable, Codable {
    /// Nothing running. Default state between sync attempts.
    case idle
    /// A sync is currently running – callers must not start a second
    /// sync for the same (org, resource) combo (idempotency guard).
    case running
    /// The last attempt failed. SyncOperation/failureReason carries
    /// a short error text (no stack trace, no PII).
    case failed
}

/// Per-resource sync tracking.
///
/// **Key:** `(orgId, resource)` is unique.
public struct SyncOperation: Hashable, Sendable, Codable {
    /// Slug of the institution this sync belongs to (tenant isolation).
    public let orgId: String

    /// Which resource is being synced.
    public let resource: SyncResource

    /// Last successful sync. `nil` = never succeeded yet (initial sync
    /// required, no delta possible).
    public var lastSuccessAt: Date?

    /// Last sync attempt (whether succeeded or failed).
    public var lastAttemptAt: Date

    /// `?filter[updated_since]=<ISO8601>` value for the next delta fetch.
    /// Set to `lastSuccessAt` after a successful sync.
    public var filterUpdatedSince: Date?

    /// Current lifecycle status.
    public var status: SyncStatus

    /// Short error text (HTTP status + class), without PII / stack trace.
    public var failureReason: String?

    /// Number of consecutive failures – relevant for backoff in the
    /// sync code.
    public var failureCount: Int

    /// Start of the last complete full fetch, i.e. the last run that could
    /// remove rows deleted on the server. `nil` = none yet.
    public var lastFullSyncAt: Date?

    /// Creates a sync state record for one resource of an organization.
    public init(
        orgId: String,
        resource: SyncResource,
        lastSuccessAt: Date? = nil,
        lastAttemptAt: Date,
        filterUpdatedSince: Date? = nil,
        status: SyncStatus = .idle,
        failureReason: String? = nil,
        failureCount: Int = 0,
        lastFullSyncAt: Date? = nil
    ) {
        self.orgId = orgId
        self.resource = resource
        self.lastSuccessAt = lastSuccessAt
        self.lastAttemptAt = lastAttemptAt
        self.filterUpdatedSince = filterUpdatedSince
        self.status = status
        self.failureReason = failureReason
        self.failureCount = failureCount
        self.lastFullSyncAt = lastFullSyncAt
    }
}
