//
//  ForumPostingResource.swift
//  StudIpCore / JsonApi / Resources
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  JSON:API type `forum-postings`, incoming representation.
//
//  A posting is a single message within a discussion. Postings nest via the
//  parent `posting` relationship. The server sends both the raw markup
//  (`content`) and the rendered body (`content-html`); only the rendered
//  body is kept for display. The author arrives as the `author` relationship
//  (a lightweight `forum-members` resource, flattened to `author-id`).
//

import Foundation

/// Incoming JSON:API resource for a forum posting (`type = "forum-postings"`).
public struct ForumPostingResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "forum-postings"

    /// Posting ID.
    public let id: String
    /// Rendered HTML body (`content-html`).
    public let contentHtml: String
    /// Posted anonymously.
    public let anonymous: Bool
    /// Creation timestamp.
    public let mkdate: Date
    /// Last edit timestamp.
    public let chdate: Date

    /// Author from the `author` relationship (a `forum-members` resource).
    public let authorId: String?
    /// Discussion from the `discussion` relationship.
    public let discussionId: String?
    /// Parent posting from the `posting` relationship (nesting), if any.
    public let parentId: String?

    enum CodingKeys: String, CodingKey {
        case id
        case contentHtml = "content-html"
        case anonymous
        case mkdate
        case chdate
        case authorId = "author-id"
        case discussionId = "discussion-id"
        case parentId = "posting-id"
    }

    /// Decodes the posting, tolerating missing / null attributes except `id`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.contentHtml = try container.decodeIfPresent(String.self, forKey: .contentHtml) ?? ""
        self.anonymous = try container.decodeIfPresent(Bool.self, forKey: .anonymous) ?? false
        self.mkdate = try container.decodeIfPresent(Date.self, forKey: .mkdate) ?? .distantPast
        self.chdate = try container.decodeIfPresent(Date.self, forKey: .chdate) ?? .distantPast
        self.authorId = try container.decodeIfPresent(String.self, forKey: .authorId)
        self.discussionId = try container.decodeIfPresent(String.self, forKey: .discussionId)
        self.parentId = try container.decodeIfPresent(String.self, forKey: .parentId)
    }
}
