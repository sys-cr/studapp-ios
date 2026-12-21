//
// MessageResource.swift
// StudIpCore / JsonApi / Resources
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// JSON:API type `messages`, incoming representation.
//
// Decoded by the JsonApiClient and converted into Message (domain).
// The body is sanitized in `Message.from` and used live only – message
// bodies are never written to the local store (data minimisation).
//
// Sender reference arrives through the `sender` relationship – the
// decoder flattens it to `sender-id` / `sender-type` (see
// JsonApiClient/decodeResource).
//

import Foundation

/// Incoming JSON:API resource for Stud.IP messages (`type = "messages"`).
public struct MessageResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "messages"

    /// Stud.IP message ID.
    public let id: String

    /// Stud.IP `attributes.subject` – subject line.
    public let subject: String

    /// Stud.IP `attributes.message` – **raw** HTML/plain body. NOT persisted
    /// directly; always route through HtmlBodySanitizer.
    public let message: String

    /// Stud.IP `attributes.is-read` – read state. Flipped by the server
    /// after `PATCH /messages/{id}` with `{"is-read": true}`.
    public let isRead: Bool

    /// Stud.IP `attributes.mkdate` – creation timestamp.
    public let mkdate: Date

    /// Sender user ID, decoded from the `relationships.sender` relation.
    /// Stud.IP 6.2 delivers it exclusively relationally, not as an attribute.
    public let senderId: String?

    /// Creates a message resource from decoded values.
    public init(
        id: String,
        subject: String,
        message: String,
        isRead: Bool,
        mkdate: Date,
        senderId: String? = nil
    ) {
        self.id = id
        self.subject = subject
        self.message = message
        self.isRead = isRead
        self.mkdate = mkdate
        self.senderId = senderId
    }

    enum CodingKeys: String, CodingKey {
        case id
        case subject
        case message
        case isRead = "is-read"
        case mkdate
        case senderId = "sender-id"
    }
}

// No `chdate` – Stud.IP's message schema (`Message.php:24-29`) only
// emits `subject`, `message`, `mkdate`, `is-read`, `priority`, `tags`.
// Messages are immutable in Stud.IP (`PATCH /messages/{id}` only
// allows `is-read`), so there is no edit date. The domain mapper sets
// `Message.chdate = mkdate` (see `Message.from(...)`).
