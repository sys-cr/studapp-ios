//
// FileRefSyncDiff.swift
// StudIpCore / Sync
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Background sync. Diff domain model returned by a sync run so callers
// (BG-task handler, notification dispatcher, App Intents) can decide
// whether anything needs to be posted at all, and how.
//

import Foundation

/// Describes the delta of a sync run against the previous cache state.
///
/// Returned by FileRefSyncService.syncSemester(orgId:semesterId:) and
/// FileRefSyncService.syncCourse(orgId:courseId:).
///
/// **Privacy:** contains no file content or URLs – only IDs and a marker
/// whether this was the first sync run of an app session (isFirstRun).
/// The first run must **not** produce notifications, otherwise a fresh
/// cache build would be misinterpreted as a "new file!" notification –
/// no spam notifications, clarity wins.
public struct FileRefSyncDiff: Equatable, Sendable {
    /// IDs of all `FileRef`s newly present in the cache after the sync
    /// (not stored before). **Server-authoritative** – ordering not
    /// guaranteed.
    public let newFileRefIds: Set<String>

    /// IDs of `FileRef`s whose server `mkdate` or `chdate` changed
    /// (e.g. re-upload, rename). Usually small.
    public let updatedFileRefIds: Set<String>

    /// IDs of `FileRef`s the server no longer delivers in a previously
    /// known folder – removed locally by FileRefRepository.pruneFolder.
    /// We do **not** notify about these (user-driven action, not push-
    /// territory).
    public let removedFileRefIds: Set<String>

    /// Course IDs whose folder trees had at least one add / update.
    /// Drives the human-readable notification ("New file in *Algorithms*").
    public let coursesAffectedByAddOrUpdate: Set<String>

    /// `true` if this was the first full sync run of the current app
    /// session. Callers must not post user-visible notifications in that
    /// case – the "first run" is semantically a bootstrap, not an update
    /// event.
    public let isFirstRun: Bool

    /// Creates a diff; every set defaults to empty.
    public init(
        newFileRefIds: Set<String> = [],
        updatedFileRefIds: Set<String> = [],
        removedFileRefIds: Set<String> = [],
        coursesAffectedByAddOrUpdate: Set<String> = [],
        isFirstRun: Bool = false
    ) {
        self.newFileRefIds = newFileRefIds
        self.updatedFileRefIds = updatedFileRefIds
        self.removedFileRefIds = removedFileRefIds
        self.coursesAffectedByAddOrUpdate = coursesAffectedByAddOrUpdate
        self.isFirstRun = isFirstRun
    }

    /// `true` if the cache saw no change at all – the caller may silently
    /// log the sync run.
    public var isEmpty: Bool {
        self.newFileRefIds.isEmpty
            && self.updatedFileRefIds.isEmpty
            && self.removedFileRefIds.isEmpty
    }

    /// `true` if there are real user-relevant changes that justify a
    /// notification. Three conditions, all required:
    /// 1. At least one new file (updates alone are rarely push-worthy).
    /// 2. Not the first run (see isFirstRun).
    /// 3. At least one course affected (the notification body needs the
    ///    course name for human-readable phrasing).
    public var warrantsNotification: Bool {
        !self.isFirstRun
            && !self.newFileRefIds.isEmpty
            && !self.coursesAffectedByAddOrUpdate.isEmpty
    }

    /// Union of two diffs (e.g. when sync runs per course and the service
    /// caller aggregates the per-course diffs).
    public func merged(with other: FileRefSyncDiff) -> FileRefSyncDiff {
        FileRefSyncDiff(
            newFileRefIds: self.newFileRefIds.union(other.newFileRefIds),
            updatedFileRefIds: self.updatedFileRefIds.union(other.updatedFileRefIds),
            removedFileRefIds: self.removedFileRefIds.union(other.removedFileRefIds),
            coursesAffectedByAddOrUpdate:
            self.coursesAffectedByAddOrUpdate.union(other.coursesAffectedByAddOrUpdate),
            isFirstRun: self.isFirstRun && other.isFirstRun
        )
    }
}
