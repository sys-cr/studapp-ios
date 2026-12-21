//
//  EventRepository.swift
//  StudIpCore / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Persistence contract for Stud.IP events.
//
//  Platform-neutral protocol. The implementation lives in `StudIpPlatform`
//  (`CoreDataEventRepository`). Tenant isolation is systemic via `orgId`.
//

import Foundation

/// CRUD + tenant isolation for Event records.
///
/// Key: `(id, orgId)`.
public protocol EventRepository: Actor {
    /// Inserts a single event or replaces the existing `(id, orgId)`
    /// pair (idempotent).
    func upsert(_ event: Event) async throws

    /// Bulk variant for full page loads.
    func upsertAll(_ events: [Event]) async throws

    /// Upserts `events` and deletes every other row of `orgId` in one
    /// transaction. Only for a complete full fetch – rows missing from it
    /// were deleted on the server.
    func reconcileAll(_ events: [Event], orgId: String) async throws

    /// Finds a single event.
    func find(id: String, orgId: String) async throws -> Event?

    /// All events of an organization, sorted by `start` ascending
    /// (next event first – typical schedule ordering).
    func all(forOrgId orgId: String) async throws -> [Event]

    /// Events in a closed date range (e.g. "this week", "today").
    /// Sorted by `start` ascending.
    ///
    /// Inclusive on both ends: an event with `start == range.lowerBound`
    /// is included, an event with `end == range.upperBound` likewise.
    /// Multi-day events are returned when they **overlap** the range
    /// (not only when fully contained).
    func inRange(
        _ range: ClosedRange<Date>,
        orgId: String
    ) async throws -> [Event]

    /// All events of a specific course. Does **not** include global
    /// organization events (`courseId == nil`).
    func forCourse(_ courseId: String, orgId: String) async throws -> [Event]

    /// Tenant cleanup on logout / GDPR data-deletion trigger.
    func deleteAll(forOrgId orgId: String) async throws
}
