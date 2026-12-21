//
//  AnnouncementRepository.swift
//  StudIpCore / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Persistence contract for Stud.IP news / announcements.
//
//  Platform-neutral protocol. The implementation lives in `StudIpPlatform`
//  (`CoreDataAnnouncementRepository`). Tenant isolation is systemic via
//  the `orgId` filter in every lookup method.
//

import Foundation

/// CRUD + tenant isolation for Announcement records.
///
/// Key: `(id, orgId)` – see Announcement.
public protocol AnnouncementRepository: Actor {
    /// Inserts a single announcement or replaces the existing
    /// `(id, orgId)` pair. Course assignments add up: the passed
    /// `courseIds` join the stored ones, and a stored `seminarId` is never
    /// replaced by `nil` – a partial fetch (user feed, one course) does not
    /// know the other assignments.
    func upsert(_ announcement: Announcement) async throws

    /// Bulk variant for full page loads.
    func upsertAll(_ announcements: [Announcement]) async throws

    /// Upserts `announcements` and deletes every other row of `orgId` in one
    /// transaction. Only for a complete full fetch – rows missing from it
    /// were deleted on the server. The course assignments of the passed
    /// values replace the stored ones: a complete fetch knows them all.
    func reconcileAll(_ announcements: [Announcement], orgId: String) async throws

    /// Finds a single announcement.
    func find(id: String, orgId: String) async throws -> Announcement?

    /// All announcements of an organization, sorted by `chdate`
    /// descending (most recent first – typical list ordering).
    func all(forOrgId orgId: String) async throws -> [Announcement]

    /// Announcements tied to a specific course. Does **not** include
    /// global organization news (`seminarId == nil`).
    func forSeminar(_ seminarId: String, orgId: String) async throws -> [Announcement]

    /// Removes a single announcement – after it was deleted on the server,
    /// or the server reported it gone. A missing row is not an error.
    func delete(id: String, orgId: String) async throws

    /// Tenant cleanup on logout / GDPR data-deletion trigger.
    func deleteAll(forOrgId orgId: String) async throws
}
