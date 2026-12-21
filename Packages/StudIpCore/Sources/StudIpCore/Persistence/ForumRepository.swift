//
//  ForumRepository.swift
//  StudIpCore / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Persistence contracts for the Stud.IP forum.
//
//  Platform-neutral protocols; the Core Data implementations live in
//  `StudIpPlatform`. Tenant isolation is systemic via the `orgId` filter in
//  every lookup. The forum is course-scoped, so reconcile and list methods
//  work per course (discussions) or per discussion (postings): a full fetch of one scope may delete rows that vanished
//  on
//  the server, but never touches another course's or discussion's rows.
//
//  Key is `(id, orgId)` for every entity (see ForumModels).
//

import Foundation

/// CRUD + tenant isolation for forum discussions (threads).
public protocol ForumDiscussionRepository: Actor {
    /// Bulk upsert.
    func upsertAll(_ discussions: [ForumDiscussion]) async throws
    /// Upserts `discussions` and deletes every other discussion of the course
    /// in one transaction. Only for a complete fetch of the course.
    func reconcile(_ discussions: [ForumDiscussion], courseId: String, orgId: String) async throws
    /// Finds a single discussion.
    func find(id: String, orgId: String) async throws -> ForumDiscussion?
    /// All discussions of a course, sorted sticky first then by activity.
    func all(forCourseId courseId: String, orgId: String) async throws -> [ForumDiscussion]
    /// Every cached discussion of the institution, for the data export.
    func all(forOrgId orgId: String) async throws -> [ForumDiscussion]
    /// Tenant cleanup on logout.
    func deleteAll(forOrgId orgId: String) async throws
}

/// CRUD + tenant isolation for forum postings.
public protocol ForumPostingRepository: Actor {
    /// Bulk upsert.
    func upsertAll(_ postings: [ForumPosting]) async throws
    /// Upserts `postings` and deletes every other posting of the discussion in
    /// one transaction. Only for a complete fetch of the discussion.
    func reconcile(_ postings: [ForumPosting], discussionId: String, orgId: String) async throws
    /// All postings of a discussion, sorted by `mkdate` ascending.
    func forDiscussion(_ discussionId: String, orgId: String) async throws -> [ForumPosting]
    /// Every cached posting of the institution, for the data export and for
    /// counting what hidden people wrote.
    func all(forOrgId orgId: String) async throws -> [ForumPosting]
    /// Tenant cleanup on logout.
    func deleteAll(forOrgId orgId: String) async throws
}
