//
// SemesterRepository.swift
// StudIpCore / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Persistence contract for Stud.IP semesters.
//
// Platform-neutral protocol. The implementation lives in `StudIpPlatform`
// (`CoreDataSemesterRepository`). Tenant isolation is systemic via `orgId`.
//

import Foundation

/// CRUD + tenant isolation for Semester records.
///
/// Key: `(id, orgId)`.
public protocol SemesterRepository: Actor {
    /// Inserts a single semester or replaces the existing `(id, orgId)`
    /// pair (idempotent).
    func upsert(_ semester: Semester) async throws

    /// Bulk variant for full page loads.
    func upsertAll(_ semesters: [Semester]) async throws

    /// Finds a single semester.
    func find(id: String, orgId: String) async throws -> Semester?

    /// All semesters of an organization, sorted chronologically ascending
    /// (see `Semester.chronological(_:_:)`).
    func all(forOrgId orgId: String) async throws -> [Semester]

    /// Returns the semester with `isCurrent == true`. Trusts the server
    /// flag – if the server has no current semester set (rare but
    /// possible), the repository returns `nil`.
    func current(forOrgId orgId: String) async throws -> Semester?

    /// Tenant cleanup on logout / GDPR data-deletion trigger.
    func deleteAll(forOrgId orgId: String) async throws
}
