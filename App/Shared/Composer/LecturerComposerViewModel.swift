//
//  LecturerComposerViewModel.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the lecturer-broadcast composer. One view model
//  drives two modes (Rundmail / announcement) so they share the same
//  layout, validation and send pipeline; the persistence target
//  diverges only in the final repository call.
//
//  Lifecycle:
//    - One `LecturerComposerViewModel` per Sheet show. `Identifiable`
//      via object identity so `.sheet(item: ...)` reacts to the
//      open / close transitions.
//    - On send the view-model goes editing → sending → sent. On
//      `.sent` the host closes the sheet and surfaces a confirmation
//      toast carrying the recipient count.
//    - Editing an existing announcement starts in `.loading` while the
//      stored text is fetched (see `LecturerComposerViewModel+Editing`),
//      then follows the same editing → sending → sent path with a PATCH.
//
//  The composer runs against ``LecturerCommunicationRepository``,
//  implemented by ``JsonApiLecturerCommunicationRepository`` against
//  the Stud.IP 6.2 JSON:API.
//

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpUI

/// View model for ``LecturerComposerView``.
@Observable
@MainActor
final class LecturerComposerViewModel: Identifiable {
    nonisolated var id: ObjectIdentifier {
        ObjectIdentifier(self)
    }

    /// What the composer is composing.
    enum Mode: Equatable {
        /// Rundmail – direct message to every course participant.
        case massMail
        /// Announcement – course-bound news entry.
        case announcement
        /// Changing an announcement that already exists.
        case editAnnouncement

        /// Both announcement modes share the expiry section.
        var isAnnouncement: Bool {
            self != .massMail
        }
    }

    /// UI phase of the composer.
    enum SendState: Equatable {
        /// Fetching the stored announcement before it can be edited.
        case loading
        case editing
        case sending
        case sentSuccess(recipientCount: Int)
        /// Translation-key snapshot of the user-visible error message.
        case failed(messageKey: String)
    }

    // MARK: - Inputs (UI-bound)

    var subject: String = ""
    var body: String = ""

    /// Optional expiry – only relevant for ``Mode/announcement``.
    /// `nil` = no auto-expiry (the announcement stays visible until
    /// the lecturer retracts it).
    var expiresAt: Date?

    /// Whether the announcement uses an expiry date. UI toggle binds
    /// here; flipping it `false` clears the date.
    var hasExpiry: Bool = false {
        didSet {
            if self.hasExpiry == false {
                self.expiresAt = nil
            } else if self.expiresAt == nil {
                // Default: one week from now.
                self.expiresAt = Calendar.current.date(byAdding: .day, value: 7, to: Date())
            }
        }
    }

    // MARK: - Output

    var sendState: SendState = .editing

    /// Whether the last failure can be retried (offline, server error);
    /// the error alert then offers "Try again".
    var failureIsRetryable = false

    /// A send without an answer. It may have arrived, so the next one looks
    /// it up first.
    @ObservationIgnored private var unansweredSend: UnansweredSend?

    // MARK: - Context

    let mode: Mode
    let courseId: String
    let courseTitle: String
    let orgId: String

    // MARK: - Dependencies

    private let repository: (any LecturerCommunicationRepository)?

    /// Edit mode only: what is being edited and the editor that saves it.
    let editing: EditingState?

    static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.courses.lecturer_composer"
    )

    // MARK: - Inits

    /// Production init.
    init(
        mode: Mode,
        courseId: String,
        courseTitle: String,
        orgId: String,
        repository: any LecturerCommunicationRepository
    ) {
        self.mode = mode
        self.courseId = courseId
        self.courseTitle = courseTitle
        self.orgId = orgId
        self.repository = repository
        self.editing = nil
    }

    /// Preview init – `send()` becomes a no-op.
    init(
        mode: Mode,
        courseId: String = "preview-course",
        courseTitle: String = "Vorschau-Veranstaltung",
        orgId: String = "preview-org",
        initialSubject: String = "",
        initialBody: String = "",
        initialState: SendState = .editing
    ) {
        self.mode = mode
        self.courseId = courseId
        self.courseTitle = courseTitle
        self.orgId = orgId
        self.subject = initialSubject
        self.body = initialBody
        self.sendState = initialState
        self.repository = nil
        self.editing = nil
        self.openedWith = (initialSubject, initialBody)
    }

    /// Edit init: opens on the cached copy and loads the stored one with
    /// ``prepareForEditing()`` before anything can be changed.
    init(
        editing announcement: Announcement,
        courseId: String,
        courseTitle: String,
        orgId: String,
        editor: LecturerAnnouncementEditor
    ) {
        self.mode = .editAnnouncement
        self.courseId = courseId
        self.courseTitle = courseTitle
        self.orgId = orgId
        self.repository = nil
        self.editing = EditingState(announcementId: announcement.id, editor: editor)
        self.subject = announcement.topic
        self.body = announcement.bodyPlain
        // A stored end is the midnight after the last visible day.
        self.expiresAt = announcement.expire.map { $0.addingTimeInterval(-1) }
        self.hasExpiry = self.expiresAt != nil
        self.sendState = .loading
        self.openedWith = (announcement.topic, announcement.bodyPlain)
    }

    /// Subject and body as the composer opened.
    @ObservationIgnored var openedWith: (subject: String, body: String) = ("", "")

    /// Whether cancelling would throw away text the user wrote – in edit
    /// mode also a changed visibility date.
    var hasUnsavedText: Bool {
        Self.normalized(self.subject) != Self.normalized(self.openedWith.subject)
            || Self.normalized(self.body) != Self.normalized(self.openedWith.body)
            || self.expiryChanged
    }

    static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Validation

    /// `true` when subject + body are non-empty and no send is in
    /// progress.
    var canSend: Bool {
        let trimmedSubject = self.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = self.body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSubject.isEmpty, !trimmedBody.isEmpty else { return false }
        if self.mode.isAnnouncement, self.hasExpiry, self.expiresAt == nil {
            return false
        }
        switch self.sendState {
        case .sending, .loading: return false
        default: break
        }
        if let editing {
            return editing.original != nil && editing.isRemoved == false && self.hasUnsavedText
        }
        return true
    }

    /// User-facing copy keys for the mode (title, send button, …).
    var copy: LecturerComposerCopy {
        switch self.mode {
        case .massMail:
            LecturerComposerCopy(
                titleKey: "feat.courses.lecturer_composer.massmail.title",
                subjectPlaceholderKey: "feat.courses.lecturer_composer.massmail.subject.placeholder",
                bodyPlaceholderKey: "feat.courses.lecturer_composer.massmail.body.placeholder",
                hintKey: "feat.courses.lecturer_composer.massmail.hint",
                sendButtonKey: "feat.courses.lecturer_composer.massmail.send",
                sendingLabelKey: "feat.courses.lecturer_composer.massmail.sending"
            )
        case .announcement:
            LecturerComposerCopy(
                titleKey: "feat.courses.lecturer_composer.announce.title",
                subjectPlaceholderKey: "feat.courses.lecturer_composer.announce.subject.placeholder",
                bodyPlaceholderKey: "feat.courses.lecturer_composer.announce.body.placeholder",
                hintKey: "feat.courses.lecturer_composer.announce.hint",
                sendButtonKey: "feat.courses.lecturer_composer.announce.send",
                sendingLabelKey: "feat.courses.lecturer_composer.announce.sending"
            )
        case .editAnnouncement:
            LecturerComposerCopy(
                titleKey: "feat.courses.lecturer_composer.edit.title",
                subjectPlaceholderKey: "feat.courses.lecturer_composer.announce.subject.placeholder",
                bodyPlaceholderKey: "feat.courses.lecturer_composer.announce.body.placeholder",
                hintKey: "feat.courses.lecturer_composer.announce.hint",
                sendButtonKey: "feat.courses.lecturer_composer.edit.save",
                sendingLabelKey: "feat.courses.lecturer_composer.edit.saving"
            )
        }
    }

    /// Set while the alert is about a send without an answer.
    private var notice: ComposerNotice? {
        guard case let .failed(messageKey) = self.sendState else { return nil }
        return ComposerNotice(messageKey: messageKey)
    }

    /// Title of the error alert.
    var errorTitleKey: LocalizedStringResource {
        switch self.mode {
        case .massMail, .announcement:
            self.notice?.titleKey ?? "feat.courses.lecturer_composer.error.title"
        case .editAnnouncement:
            self.editing?.original == nil
                ? "feat.courses.lecturer_composer.edit.error.load_title"
                : "feat.courses.lecturer_composer.edit.error.title"
        }
    }

    // MARK: - Send

    func send() async {
        if self.mode == .editAnnouncement {
            await self.save()
            return
        }
        guard self.canSend, let repository = self.repository else { return }

        self.sendState = .sending
        let trimmedSubject = self.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = self.body.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            let result: LecturerSendResult = switch self.mode {
            case .massMail:
                try await repository.sendMassMail(
                    LecturerMassMailInput(
                        courseId: self.courseId,
                        orgId: self.orgId,
                        subject: trimmedSubject,
                        body: trimmedBody,
                        earlier: self.unansweredSend
                    )
                )
            case .announcement, .editAnnouncement:
                try await repository.sendAnnouncement(
                    LecturerAnnouncementInput(
                        courseId: self.courseId,
                        orgId: self.orgId,
                        title: trimmedSubject,
                        body: trimmedBody,
                        expiresAt: self.hasExpiry ? self.expiresAt : nil,
                        earlier: self.unansweredSend
                    )
                )
            }
            self.sendState = .sentSuccess(recipientCount: result.recipientCount)
        } catch let error as LecturerCommunicationError {
            self.remember(error)
            self.sendState = Self.mapError(error)
        } catch is CancellationError {
            self.sendState = .editing
        } catch {
            Self.logger.error(
                "Lecturer send failed: \(error.localizedDescription, privacy: .public)"
            )
            self.sendState = .failed(messageKey: "feat.courses.lecturer_composer.error.network")
        }
    }

    /// Keeps or drops the send without an answer. Any other error leaves an
    /// earlier one as unclear as it was.
    private func remember(_ error: LecturerCommunicationError) {
        switch error {
        case let .unconfirmed(attempt): self.unansweredSend = attempt
        case .earlierArrived: self.unansweredSend = nil
        default: break
        }
    }

    /// Clears `.failed` so the composer goes back to editing – the
    /// view calls this when the user dismisses the error alert.
    func dismissError() {
        if case .failed = self.sendState {
            self.sendState = .editing
        }
    }

    /// "Try again" from the error alert: repeats what failed.
    func retry() async {
        guard case .failed = self.sendState else { return }
        self.failureIsRetryable = false
        if let editing, editing.original == nil {
            await self.prepareForEditing()
        } else {
            self.sendState = .editing
            await self.send()
        }
    }

    // MARK: - Helpers

    private static func mapError(_ error: LecturerCommunicationError) -> SendState {
        switch error {
        case .notALecturer:
            .failed(messageKey: "feat.courses.lecturer_composer.error.not_a_lecturer")
        case .rateLimited:
            .failed(messageKey: "feat.courses.lecturer_composer.error.rate_limited")
        case .noRecipients:
            .failed(messageKey: "feat.courses.lecturer_composer.error.no_recipients")
        case .unconfirmed:
            .failed(messageKey: ComposerNotice.unconfirmed.messageKey)
        case .earlierArrived:
            .failed(messageKey: ComposerNotice.earlierArrived.messageKey)
        case .network, .notFound, .invalidInput:
            .failed(messageKey: "feat.courses.lecturer_composer.error.network")
        }
    }
}

/// Mode-specific copy bundle. Keeps the view's switch statement out
/// of the body builder.
struct LecturerComposerCopy: Equatable {
    let titleKey: LocalizedStringResource
    let subjectPlaceholderKey: LocalizedStringResource
    let bodyPlaceholderKey: LocalizedStringResource
    let hintKey: LocalizedStringResource
    let sendButtonKey: LocalizedStringResource
    let sendingLabelKey: LocalizedStringResource
}
