//
// ScheduleSlotRepository.swift
// StudIpCore / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Persistence contract for weekly schedule blocks.
//
// Platform-neutral protocol. The implementation lives in `StudIpPlatform`
// (`CoreDataScheduleSlotRepository`, schema v3). Tenant isolation is
// systemic via the `orgId` filter in every lookup method.
//
// Stud.IP delivers `GET /users/{me}/schedule` as a heterogeneous
// `data` array with two resource types – see ScheduleSlot.Origin.
// We persist both under a shared key `(id, orgId)`, because the ID
// namespaces (`schedule-entries-…` vs. `seminar-cycle-dates-…`) are
// globally unique in Stud.IP.
//

import Foundation

/// CRUD + tenant isolation for ScheduleSlot records.
///
/// Key: `(id, orgId)`.
public protocol ScheduleSlotRepository: Actor {
    /// Inserts a single slot or replaces the existing `(id, orgId)` pair
    /// (idempotent).
    func upsert(_ slot: ScheduleSlot) async throws

    /// Bulk variant for full schedule page loads.
    func upsertAll(_ slots: [ScheduleSlot]) async throws

    /// Atomic reconcile: replaces all slots of an organization with the
    /// given fresh list. Records previously in the cache and no longer in
    /// `slots` are deleted.
    ///
    /// Used by the schedule sync (`/users/{id}/schedule`), which delivers
    /// the user's full weekly schedule – stale records (e.g. unenrolled
    /// courses) are reliably discarded. Atomic (one repository
    /// transaction) – the UI never sees an empty window between delete
    /// and upsert.
    func replaceAll(forOrgId orgId: String, with slots: [ScheduleSlot]) async throws

    /// Finds a single slot.
    func find(id: String, orgId: String) async throws -> ScheduleSlot?

    /// All slots of an organization, sorted by weekday ascending
    /// (Sunday = 0 → Saturday = 6), and within the same weekday by
    /// start time ascending – matches the weekly view.
    func all(forOrgId orgId: String) async throws -> [ScheduleSlot]

    /// All slots of a specific weekday (0 = Sun, 1 = Mon, …).
    /// Sorted by start time ascending.
    func forWeekday(_ weekday: Int, orgId: String) async throws -> [ScheduleSlot]

    /// All slots belonging to a specific course (`Origin.course`).
    /// Personal slots (`Origin.personal`) are excluded.
    func forCourse(_ courseId: String, orgId: String) async throws -> [ScheduleSlot]

    /// Tenant cleanup on logout / GDPR data-deletion trigger.
    func deleteAll(forOrgId orgId: String) async throws
}
