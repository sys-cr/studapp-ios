//
// CourseRepository.swift
// StudIpCore / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Persistence contract for Stud.IP courses.
//
// Platform-neutral protocol. The implementation lives in `StudIpPlatform`
// (`CoreDataCourseRepository`). Tenant isolation is systemic via `orgId`.
//

import Foundation

/// CRUD + tenant isolation for Course records.
///
/// Key: `(id, orgId)`.
public protocol CourseRepository: Actor {
    /// Inserts a single course or replaces the existing `(id, orgId)`
    /// pair (idempotent).
    func upsert(_ course: Course) async throws

    /// Bulk variant for full page loads.
    func upsertAll(_ courses: [Course]) async throws

    /// Finds a single course.
    func find(id: String, orgId: String) async throws -> Course?

    /// All courses of an organization, sorted alphabetically by `title`.
    func all(forOrgId orgId: String) async throws -> [Course]

    /// All courses of a semester (by title).
    func forSemester(_ semesterId: String, orgId: String) async throws -> [Course]

    /// Atomic reconcile: deletes every cached course for
    /// `(orgId, semesterId)` and re-inserts `courses`. Used by the
    /// course sync to keep the cache in sync with the
    /// `/users/<id>/courses?filter[semester]=…` response – without
    /// this, a previous user's enrolments on the same org/semester
    /// would stay in the cache forever (the upsert-only flow
    /// surfaces stale entries as "courses I have no relationship
    /// with"). `courses` must already
    /// carry `semesterId == <given>` – caller's contract.
    func replaceAllForSemester(
        _ semesterId: String,
        orgId: String,
        with courses: [Course]
    ) async throws

    /// Updates only `Course.colorGroup`, without mutating the rest of the
    /// record. Called by the membership sync after the
    /// `course-memberships` fetch.
    func updateColorGroup(_ value: Int, id: String, orgId: String) async throws

    /// Tenant cleanup on logout / GDPR data-deletion trigger.
    func deleteAll(forOrgId orgId: String) async throws
}
