//
//  AnnouncementActionsModel.swift
//  App / Features / Announcements
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  "Edit" and "Delete" on an existing announcement, for the course's
//  lecturers and tutors. Every screen that offers the actions (the
//  course's announcement list, the announcement detail) owns one model;
//  it opens the edit composer, asks before deleting, runs the delete and
//  reports what changed so the screen's list follows at once.
//
//  Who may act is Stud.IP's call (`StudipNews::havePermission`): the
//  author, root, or tutor/lecturer rights in the announcement's courses
//  (all of them for a delete). The app shows the actions to a course's
//  tutors and lecturers and turns a 403 into "no permission".
//

import Foundation
import Observation
import OSLog
import StudIpCore

/// What a screen needs to offer editing and deleting in one course.
struct AnnouncementEditingContext {
    let editor: LecturerAnnouncementEditor
    let orgId: String
    let courseId: String
    let courseTitle: String
}

/// A change to an announcement the list should apply.
enum AnnouncementChange: Equatable {
    case updated(Announcement)
    case deleted(id: String)
}

/// Drives the edit composer and the delete flow for one screen.
@Observable
@MainActor
final class AnnouncementActionsModel {
    /// A delete that failed, kept for the error alert.
    struct DeleteFailure: Equatable {
        let announcement: Announcement
        let messageKey: String
        let isRetryable: Bool
    }

    let context: AnnouncementEditingContext

    /// Open edit composer; `nil` when closed.
    var composer: LecturerComposerViewModel?

    /// Announcement waiting for the delete confirmation.
    var pendingDelete: Announcement?

    /// A delete is on its way to the server.
    private(set) var isDeleting = false

    /// Last delete failure, shown as an alert.
    var deleteFailure: DeleteFailure?

    /// Called after a successful save or delete.
    @ObservationIgnored var onChange: (AnnouncementChange) -> Void = { _ in }

    private static let logger = Logger(subsystem: "de.studapp2.open", category: "feat.announcements.manage")

    init(context: AnnouncementEditingContext) {
        self.context = context
    }

    // MARK: - Edit

    /// Opens the composer prefilled with the announcement.
    func edit(_ announcement: Announcement) {
        self.composer = LecturerComposerViewModel(
            editing: announcement,
            courseId: self.context.courseId,
            courseTitle: self.context.courseTitle,
            orgId: self.context.orgId,
            editor: self.context.editor
        )
    }

    /// The composer closed: pass on a save, or drop an announcement the
    /// server no longer has.
    func composerClosed(_ composer: LecturerComposerViewModel) {
        if let saved = composer.editing?.saved {
            self.onChange(.updated(saved))
        } else if let editing = composer.editing, editing.isRemoved {
            self.onChange(.deleted(id: editing.announcementId))
        }
        self.composer = nil
    }

    // MARK: - Delete

    /// Asks before deleting.
    func requestDelete(_ announcement: Announcement) {
        self.pendingDelete = announcement
    }

    /// Deletes on the server and in the cache. Returns `true` when the
    /// announcement is gone.
    @discardableResult
    func delete(_ announcement: Announcement) async -> Bool {
        guard self.isDeleting == false else { return false }
        self.pendingDelete = nil
        self.deleteFailure = nil
        self.isDeleting = true
        defer { self.isDeleting = false }
        do {
            try await self.context.editor.delete(id: announcement.id, orgId: self.context.orgId)
            self.onChange(.deleted(id: announcement.id))
            return true
        } catch is CancellationError {
            return false
        } catch {
            let failure = LecturerComposerViewModel.editFailure(for: error)
            Self.logger.notice("announcement delete failed: \(String(describing: failure), privacy: .public)")
            self.deleteFailure = DeleteFailure(
                announcement: announcement,
                messageKey: failure == .forbidden
                    ? "feat.announcements.manage.delete.error.forbidden"
                    : "feat.announcements.manage.delete.error.network",
                isRetryable: failure.isRetryable
            )
            return false
        }
    }
}
