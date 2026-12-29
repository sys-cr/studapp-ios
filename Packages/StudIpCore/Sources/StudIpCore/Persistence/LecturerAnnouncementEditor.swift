//
//  LecturerAnnouncementEditor.swift
//  StudIpCore / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Edits and deletes a course announcement on the server and keeps the
//  local announcement cache in step, so lists and the detail show the
//  result without waiting for the next sync.
//
//  The cache only changes after the server confirmed: a failed save or
//  delete leaves it as it was. A 404 means the announcement is already
//  gone on the server, so the cached row goes too – for a delete that is
//  the outcome the lecturer asked for and counts as success.
//

import Foundation

/// Server write plus cache update for editing and deleting announcements.
public actor LecturerAnnouncementEditor {
    private let remote: any LecturerCommunicationRepository
    private let cache: any AnnouncementRepository
    /// Session generation; an answer that arrives after a sign-out is not
    /// cached.
    private let sessionEpoch: SessionEpoch

    /// - Parameters:
    ///   - remote: Talks to Stud.IP.
    ///   - cache: Local announcement store, updated after the server confirmed.
    ///   - sessionEpoch: Session generation; an answer that arrives after a
    ///       sign-out is not cached.
    public init(
        remote: any LecturerCommunicationRepository,
        cache: any AnnouncementRepository,
        sessionEpoch: SessionEpoch = .shared
    ) {
        self.remote = remote
        self.cache = cache
        self.sessionEpoch = sessionEpoch
    }

    /// Loads the stored announcement for the composer. A 404 drops the
    /// cached copy before the error reaches the caller.
    public func load(id: String, orgId: String) async throws -> EditableAnnouncement {
        do {
            return try await self.remote.announcementForEditing(id: id, orgId: orgId)
        } catch LecturerCommunicationError.notFound {
            try? await self.cache.delete(id: id, orgId: orgId)
            throw LecturerCommunicationError.notFound
        }
    }

    /// Saves the update and writes the server's answer into the cache.
    /// Returns the announcement as now stored.
    public func save(_ update: LecturerAnnouncementUpdate) async throws -> Announcement {
        let epoch = self.sessionEpoch.current
        let resource: AnnouncementResource
        do {
            resource = try await self.remote.updateAnnouncement(update)
        } catch LecturerCommunicationError.notFound {
            try? await self.cache.delete(id: update.original.id, orgId: update.orgId)
            throw LecturerCommunicationError.notFound
        }
        let saved = Announcement.from(resource: resource, orgId: update.orgId, seminarId: update.courseId)
        guard self.sessionEpoch.isCurrent(epoch) else { return saved }
        // A cache write failing is no reason to report the save as failed:
        // the server holds the change and the next sync brings it in.
        try? await self.cache.upsert(saved)
        return await (try? self.cache.find(id: saved.id, orgId: saved.orgId)) ?? saved
    }

    /// Deletes the announcement on the server and from the cache. An
    /// announcement the server no longer knows counts as deleted.
    public func delete(id: String, orgId: String) async throws {
        do {
            try await self.remote.deleteAnnouncement(id: id, orgId: orgId)
        } catch LecturerCommunicationError.notFound {
            // Already gone – fall through and drop the cached copy.
        }
        try? await self.cache.delete(id: id, orgId: orgId)
    }
}
