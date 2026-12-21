//
//  AnnouncementResource.swift
//  StudIpCore / JsonApi / Resources
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  JSON:API type `news`, incoming representation.
//
//  Decoded exclusively by the JsonApiClient and immediately converted
//  via Announcement/from(resource:orgId:seminarId:) into the domain
//  representation – the raw HTML body in `body` is not persisted.
//

import Foundation

/// Incoming JSON:API resource for Stud.IP news (`type = "news"`).
///
/// The `attributes` are flat-decoded by the JsonApiClient – `id`
/// comes from the JSON:API resource top level, the rest from the
/// `attributes` object.
///
/// **Wire format (Stud.IP 6.2):**
/// `id, title, content, mkdate, chdate, publication-start,
/// publication-end, comments-allowed`. The pre-6.0 Stud.IP names
/// The wire format uses `title` / `content` / `publication-end`; the
/// Swift property names are `topic`, `body`, `expire` so downstream
/// code (domain mapping, persistence, UI) shares one vocabulary,
/// and route the wire-format names through `CodingKeys` + a custom
/// initializer.
public struct AnnouncementResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "news"

    /// Stud.IP news ID.
    public let id: String

    /// Stud.IP `attributes.title` (was `topic` pre-6.0) – title / subject.
    public let topic: String

    /// Stud.IP `attributes.content` (was `body` pre-6.0) – **raw** HTML
    /// body. Never persist or render directly; always route through
    /// HtmlBodySanitizer.
    public let body: String

    /// Stud.IP `attributes.mkdate` – creation timestamp.
    public let mkdate: Date

    /// Stud.IP `attributes.chdate` – modification timestamp.
    public let chdate: Date

    /// Stud.IP `attributes.publication-end` (was `expire` pre-6.0) –
    /// optional expiry date.
    public let expire: Date?

    /// Creates an announcement resource from decoded values.
    public init(
        id: String,
        topic: String,
        body: String,
        mkdate: Date,
        chdate: Date,
        expire: Date? = nil
    ) {
        self.id = id
        self.topic = topic
        self.body = body
        self.mkdate = mkdate
        self.chdate = chdate
        self.expire = expire
    }

    enum CodingKeys: String, CodingKey {
        case id
        case topic = "title"
        case body = "content"
        case mkdate
        case chdate
        case expire = "publication-end"
    }

    /// Decodes the announcement, tolerating missing or `null` attributes except `id`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        // Tolerate omission / null on every attribute except `id`. The
        // server is consistent today, but news authoring tools could
        // legally produce a record with e.g. an empty body.
        self.topic = try container.decodeIfPresent(String.self, forKey: .topic) ?? ""
        self.body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
        self.mkdate = try container.decodeIfPresent(Date.self, forKey: .mkdate) ?? .distantPast
        self.chdate = try container.decodeIfPresent(Date.self, forKey: .chdate) ?? .distantPast
        self.expire = try container.decodeIfPresent(Date.self, forKey: .expire)
    }
}
