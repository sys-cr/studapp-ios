//
//  LecturerComposerViewModel+Editing.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Edit mode of the lecturer composer: load the stored announcement,
//  prefill the fields, and save only what changed.
//
//  The composer edits plain text. A body written in the web editor is
//  HTML; the composer shows its text and leaves the stored content alone
//  unless the lecturer changes the text (a hint says the formatting goes
//  then). Titles and bodies never reach the log.
//

import Foundation
import Observation
import OSLog
import StudIpCore

extension LecturerComposerViewModel {
    /// What an edit composer works on.
    @Observable
    @MainActor
    final class EditingState {
        /// Stud.IP news ID.
        let announcementId: String
        /// Saves and deletes, and keeps the cache in step.
        let editor: LecturerAnnouncementEditor
        /// The stored announcement; `nil` until loaded.
        fileprivate(set) var original: EditableAnnouncement?
        /// Last visible day as loaded, for change detection.
        fileprivate(set) var openedExpiry: Date?
        /// The server reported the announcement gone (404).
        fileprivate(set) var isRemoved = false
        /// The announcement as stored after a successful save.
        fileprivate(set) var saved: Announcement?

        init(announcementId: String, editor: LecturerAnnouncementEditor) {
            self.announcementId = announcementId
            self.editor = editor
        }
    }

    /// `true` when the stored body is HTML from the web editor.
    var bodyIsRichText: Bool {
        self.editing?.original?.isRichText ?? false
    }

    /// Edit mode: the chosen last visible day differs from the stored one.
    var expiryChanged: Bool {
        guard let opened = self.editing?.openedExpiry, let chosen = self.expiresAt else { return false }
        return Calendar.current.isDate(opened, inSameDayAs: chosen) == false
    }

    /// Earliest day the date picker offers: today, or the stored day when
    /// that already passed (an expired announcement can still be edited).
    var earliestExpiry: Date {
        let today = Calendar.current.startOfDay(for: Date())
        guard let opened = self.editing?.openedExpiry else { return today }
        return min(today, Calendar.current.startOfDay(for: opened))
    }

    /// Loads the stored announcement and replaces the cached prefill with
    /// it. Idempotent once loaded.
    func prepareForEditing() async {
        guard let editing, editing.original == nil else { return }
        self.sendState = .loading
        do {
            let stored = try await editing.editor.load(id: editing.announcementId, orgId: self.orgId)
            editing.original = stored
            self.subject = stored.title
            self.body = stored.editableText
            self.openedWith = (stored.title, stored.editableText)
            if let day = stored.lastVisibleDay {
                self.expiresAt = day
                self.hasExpiry = true
            }
            editing.openedExpiry = self.expiresAt
            self.sendState = .editing
        } catch is CancellationError {
            self.sendState = .editing
        } catch {
            self.fail(with: error)
        }
    }

    /// Sends the changes as a PATCH. The draft stays on every failure.
    func save() async {
        guard self.canSend, let editing, let original = editing.original else { return }
        self.sendState = .sending
        let title = Self.normalized(self.subject)
        let body = Self.normalized(self.body)
        let update = LecturerAnnouncementUpdate(
            original: original,
            courseId: self.courseId,
            orgId: self.orgId,
            title: title == Self.normalized(original.title) ? nil : title,
            body: body == Self.normalized(self.openedWith.body) ? nil : body,
            lastVisibleDay: self.expiryChanged ? self.expiresAt : nil
        )
        do {
            editing.saved = try await editing.editor.save(update)
            self.sendState = .sentSuccess(recipientCount: 1)
        } catch is CancellationError {
            self.sendState = .editing
        } catch {
            self.fail(with: error)
        }
    }

    private func fail(with error: any Error) {
        let failure = Self.editFailure(for: error)
        if failure == .notFound { self.editing?.isRemoved = true }
        self.failureIsRetryable = failure.isRetryable
        if failure.isRetryable == false {
            Self.logger.notice("announcement edit refused: \(String(describing: failure), privacy: .public)")
        }
        self.sendState = .failed(messageKey: failure.messageKey)
    }

    /// Outcome classes of a failed load or save.
    enum EditFailure: Equatable {
        case forbidden, notFound, invalid, network

        var messageKey: String {
            switch self {
            case .forbidden: "feat.courses.lecturer_composer.edit.error.forbidden"
            case .notFound: "feat.courses.lecturer_composer.edit.error.removed"
            case .invalid: "feat.courses.lecturer_composer.edit.error.invalid"
            case .network: "feat.courses.lecturer_composer.edit.error.network"
            }
        }

        var isRetryable: Bool {
            self == .network
        }
    }

    /// `nonisolated static` so tests drive the mapping directly.
    nonisolated static func editFailure(for error: any Error) -> EditFailure {
        switch error as? LecturerCommunicationError {
        case .notALecturer: .forbidden
        case .notFound: .notFound
        case .invalidInput: .invalid
        case .network, .rateLimited, .noRecipients, .unconfirmed, .earlierArrived, nil: .network
        }
    }
}
