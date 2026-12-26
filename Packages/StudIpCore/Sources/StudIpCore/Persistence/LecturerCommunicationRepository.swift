//
//  LecturerCommunicationRepository.swift
//  StudIpCore / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Repository contract for lecturer broadcast actions in a course:
//    - **Rundmail (mass mail)** – sends one personal message to every
//      participant of the course. Wire shape mirrors the regular
//      message composer (`/messages` per recipient) so the same Stud.IP
//      6.2 endpoint is reused.
//    - **Announcement** – creates a `news` record bound
//      to the course. Visible in the course view and the global
//      announcements list of every participant.
//
//  Implemented by ``JsonApiLecturerCommunicationRepository`` against
//  the Stud.IP 6.2 JSON:API course-bound announcement endpoints.
//

import Foundation

/// Lecturer broadcast operations for a single course.
///
/// Both operations require the calling user to be a lecturer
/// (`dozent`) of the target course – enforced server-side; clients
/// only hide the affordance via `RoleResolver`.
public protocol LecturerCommunicationRepository: Actor {
    /// Sends one direct message to every participant of the course.
    /// Stud.IP 6.2 has no documented bulk-send endpoint – the
    /// implementation fans out into per-recipient `/messages` posts
    /// in serial (server-side rate-limit-friendly).
    ///
    /// Privacy: recipient handling stays server-side, no participant
    /// list is exposed to the caller of this method beyond a
    /// total-count for the post-send confirmation.
    ///
    /// - Parameters:
    ///   - input: Subject + body of the message.
    /// - Returns: How many recipients the server accepted.
    func sendMassMail(_ input: LecturerMassMailInput) async throws -> LecturerSendResult

    /// Creates a course-bound announcement (`news` record with
    /// `seminar_id == input.courseId`). Optional expiry mirrors the
    /// Stud.IP web-UI semantics – when omitted the news has no auto-
    /// expiry and stays visible until manually retracted.
    func sendAnnouncement(_ input: LecturerAnnouncementInput) async throws -> LecturerSendResult

    /// Returns the course's participant roster (lecturer read) from
    /// `GET /courses/{id}/memberships`: name (membership `label`), role
    /// (`permission`) and user id. Sorted teachers-first, then by name.
    func courseMembers(courseId: String, orgId: String) async throws -> [CourseMember]

    /// Loads an announcement as stored (`GET /news/{id}`) so it can be
    /// edited: raw content and the server's own publication dates.
    func announcementForEditing(id: String, orgId: String) async throws -> EditableAnnouncement

    /// Saves an edited announcement (`PATCH /news/{id}`) and returns the
    /// server's new representation.
    func updateAnnouncement(_ update: LecturerAnnouncementUpdate) async throws -> AnnouncementResource

    /// Deletes an announcement (`DELETE /news/{id}`).
    func deleteAnnouncement(id: String, orgId: String) async throws
}

// MARK: - Inputs

/// Input bundle for a Rundmail (mass message to course participants).
public struct LecturerMassMailInput: Sendable, Equatable {
    /// Course whose participants receive the mail.
    public let courseId: String
    /// Organization the course belongs to.
    public let orgId: String
    /// Mail subject.
    public let subject: String
    /// Mail body.
    public let body: String
    /// An attempt reported as ``LecturerCommunicationError/unconfirmed(_:)``.
    public let earlier: UnansweredSend?

    /// Creates a mass-mail input.
    public init(
        courseId: String,
        orgId: String,
        subject: String,
        body: String,
        earlier: UnansweredSend? = nil
    ) {
        self.courseId = courseId
        self.orgId = orgId
        self.subject = subject
        self.body = body
        self.earlier = earlier
    }
}

/// Input bundle for a course-bound announcement.
public struct LecturerAnnouncementInput: Sendable, Equatable {
    /// Course the announcement is posted to.
    public let courseId: String
    /// Organization the course belongs to.
    public let orgId: String
    /// Announcement title.
    public let title: String
    /// Announcement body.
    public let body: String
    /// Optional expiry – `nil` means the announcement stays visible
    /// until the lecturer manually retracts it.
    public let expiresAt: Date?
    /// An attempt reported as ``LecturerCommunicationError/unconfirmed(_:)``.
    public let earlier: UnansweredSend?

    /// Creates an announcement input.
    public init(
        courseId: String,
        orgId: String,
        title: String,
        body: String,
        expiresAt: Date?,
        earlier: UnansweredSend? = nil
    ) {
        self.courseId = courseId
        self.orgId = orgId
        self.title = title
        self.body = body
        self.expiresAt = expiresAt
        self.earlier = earlier
    }
}

// MARK: - Result

/// What the server (or mock) acknowledges after a successful send.
public struct LecturerSendResult: Sendable, Equatable {
    /// Number of recipients reached (for mass-mail) or `1` for a
    /// single announcement record. Used by the post-send toast /
    /// confirmation message in the composer.
    public let recipientCount: Int

    /// Server-side ID of the created record – the news ID for
    /// announcements, the ID of the first per-recipient message for
    /// mass-mail (used only as a correlation handle for logs).
    public let createdResourceId: String?

    /// Creates a send result.
    public init(recipientCount: Int, createdResourceId: String?) {
        self.recipientCount = recipientCount
        self.createdResourceId = createdResourceId
    }
}

// MARK: - Errors

/// Errors the repository can surface to the composer. Mapped to
/// translation keys by the view-model.
public enum LecturerCommunicationError: Error, Equatable, Sendable {
    /// Caller is not a lecturer of the course (or the server rejects
    /// the role check). Treated as a hard block in the UI; no retry.
    case notALecturer

    /// The course has nobody to write to; nothing was sent.
    case noRecipients

    /// No answer to the send, and Stud.IP does not list it (yet). It may
    /// have arrived; the next attempt has to carry this one along.
    case unconfirmed(UnansweredSend)

    /// The earlier attempt arrived after all. The text was changed since and
    /// the new one was not sent.
    case earlierArrived

    /// Generic network / 5xx failure before anything was sent. Composer
    /// surfaces a retry-able error sheet.
    case network(underlyingDescription: String)

    /// Server rate-limited the bulk send (429). Composer surfaces a
    /// dedicated "please try again later" hint.
    case rateLimited

    /// The announcement no longer exists on the server (404 on edit or
    /// delete) – it was removed in the meantime.
    case notFound

    /// The server refused the content (400 / 422), e.g. an empty field or
    /// an end date before the start.
    case invalidInput
}
