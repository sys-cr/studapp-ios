//
// Message.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Domain type for Stud.IP messages.
//
// Persisted state of a Stud.IP message. `bodyHtml` is always XSS-sanitized
// (`HtmlBodySanitizer`); `bodyPlain` is the plain-text fallback for
// VoiceOver, Spotlight and list snippets.
//
// Systemic tenant isolation: each message belongs to exactly one `orgId`.
// Logout = MessageRepository/deleteAll(forOrgId:).
//

import Foundation

/// A Stud.IP message (inbox entry).
///
/// Key: `(id, orgId)` – the JSON:API `id` is unique within the
/// institution, but collisions can occur across institutions.
public struct Message: Hashable, Sendable, Codable, Identifiable {
    /// JSON:API `id` of the message. Stud.IP uses 32-character hex IDs.
    public let id: String

    /// Slug of the institution this message belongs to (tenant isolation).
    public let orgId: String

    /// Subject.
    public let subject: String

    /// XSS-sanitized HTML body – safe for `WKWebView` rendering.
    /// The raw server body is **never** persisted.
    public let bodyHtml: String

    /// Plain-text fallback derived from the sanitized HTML.
    public let bodyPlain: String

    /// Sender user ID (JSON:API relationship). `nil` if the server did not
    /// provide a sender for an entry (system message).
    public let senderId: String?

    /// Sender display name (Stud.IP `formatted-name` of the included
    /// `sender` user). `nil` when unknown, e.g. a system message.
    public let senderName: String?

    /// Server read state. Set optimistically to `true` as soon as the user
    /// opens the detail view, and sent back to the server via
    /// `PATCH /messages/{id}` at the same time.
    public let isRead: Bool

    /// Creation timestamp (Stud.IP `mkdate`).
    public let mkdate: Date

    /// Last modification (Stud.IP `chdate`). Used for sorting + delta sync.
    public let chdate: Date

    /// Creates a message.
    public init(
        id: String,
        orgId: String,
        subject: String,
        bodyHtml: String,
        bodyPlain: String,
        senderId: String? = nil,
        senderName: String? = nil,
        isRead: Bool,
        mkdate: Date,
        chdate: Date
    ) {
        self.id = id
        self.orgId = orgId
        self.subject = subject
        self.bodyHtml = bodyHtml
        self.bodyPlain = bodyPlain
        self.senderId = senderId
        self.senderName = senderName
        self.isRead = isRead
        self.mkdate = mkdate
        self.chdate = chdate
    }
}

// MARK: - Mapping from JSON:API

public extension Message {
    /// Builds a `Message` from the JSON:API resource type, sanitizing the
    /// HTML body **before** persistence.
    ///
    /// - Parameters:
    /// - resource: Decoded `MessageResource` (JSON:API attributes + sender relationship).
    /// - orgId: Institution slug (tenant isolation).
    /// - senderName: Display name of the sender from the compound
    ///   document's `included` users, if the server sent it.
    static func from(
        resource: MessageResource,
        orgId: String,
        senderName: String? = nil
    ) -> Message {
        // Stud.IP messages have no `chdate` – content is immutable
        // (`PATCH /messages/{id}` only allows `is-read`). We set
        // `chdate = mkdate` so sorting/delta-sync logic keep the domain
        // contract intact.
        Message(
            id: resource.id,
            orgId: orgId,
            subject: resource.subject,
            bodyHtml: HtmlBodySanitizer.sanitize(resource.message),
            bodyPlain: HtmlBodySanitizer.plainText(resource.message),
            senderId: resource.senderId,
            senderName: senderName,
            isRead: resource.isRead,
            mkdate: resource.mkdate,
            chdate: resource.mkdate
        )
    }

    /// Returns a copy with adjusted isRead flag – e.g. for optimistic UI
    /// updates on mark-as-read.
    func withIsRead(_ value: Bool) -> Message {
        Message(
            id: self.id,
            orgId: self.orgId,
            subject: self.subject,
            bodyHtml: self.bodyHtml,
            bodyPlain: self.bodyPlain,
            senderId: self.senderId,
            senderName: self.senderName,
            isRead: value,
            mkdate: self.mkdate,
            chdate: self.chdate
        )
    }
}
