//
// BlubberThreadResource.swift
// StudIpCore / JsonApi / Resources
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// JSON:API type `blubber-threads`. The course/institute reference arrives
// as the `context` relationship (flattened to `context-id`), the unread
// count as meta on the `comments` relationship link (flattened to
// `comments-meta-unseen-comments`). Fetched with sparse fieldsets – every
// attribute except the timestamps is therefore optional on the wire.
//

import Foundation

/// Incoming JSON:API resource for a Blubber channel.
public struct BlubberThreadResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "blubber-threads"
    /// Fields the app requests; keeps the payload at a tenth of the default.
    public static let sparseFields = [
        "name", "context-type", "content-html", "is-commentable", "is-writable", "is-followed",
        "latest-activity", "visited-at", "mkdate", "chdate", "author", "context", "comments", "mentions"
    ]

    /// Thread ID.
    public let id: String
    /// Display name.
    public let name: String
    /// `public`, `private`, `course` or `institute`.
    public let contextType: String
    /// Course or institute ID from the `context` relationship.
    public let contextId: String?
    /// Opening post as typed; only present when asked for.
    public let content: String?
    /// Rendered opening post; `nil` or empty for a plain channel.
    public let contentHtml: String?
    /// May the current user comment.
    public let isCommentable: Bool
    /// May the current user edit the opening post.
    public let isWritable: Bool
    /// Does the current user follow the channel.
    public let isFollowed: Bool
    /// `mkdate` of the newest comment (Unix epoch when there is none).
    public let latestActivity: Date?
    /// Server-side visit marker (not writable through the API).
    public let visitedAt: Date?
    /// Creation timestamp.
    public let mkdate: Date
    /// Change timestamp.
    public let chdate: Date
    /// Author from the `author` relationship.
    public let authorId: String?
    /// `unseen-comments` from the `comments` relationship meta.
    public let unseenComments: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case contextType = "context-type"
        case contextId = "context-id"
        case content
        case contentHtml = "content-html"
        case isCommentable = "is-commentable"
        case isWritable = "is-writable"
        case isFollowed = "is-followed"
        case latestActivity = "latest-activity"
        case visitedAt = "visited-at"
        case mkdate
        case chdate
        case authorId = "author-id"
        case unseenComments = "comments-meta-unseen-comments"
    }

    /// Decodes with sparse-fieldset tolerance: absent flags read as `false`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.contextType = try container.decodeIfPresent(String.self, forKey: .contextType) ?? "public"
        self.contextId = try container.decodeIfPresent(String.self, forKey: .contextId)
        self.content = try container.decodeIfPresent(String.self, forKey: .content)
        self.contentHtml = try container.decodeIfPresent(String.self, forKey: .contentHtml)
        self.isCommentable = try container.decodeIfPresent(Bool.self, forKey: .isCommentable) ?? false
        self.isWritable = try container.decodeIfPresent(Bool.self, forKey: .isWritable) ?? false
        self.isFollowed = try container.decodeIfPresent(Bool.self, forKey: .isFollowed) ?? false
        self.latestActivity = try container.decodeIfPresent(Date.self, forKey: .latestActivity)
        self.visitedAt = try container.decodeIfPresent(Date.self, forKey: .visitedAt)
        self.mkdate = try container.decode(Date.self, forKey: .mkdate)
        self.chdate = try container.decode(Date.self, forKey: .chdate)
        self.authorId = try container.decodeIfPresent(String.self, forKey: .authorId)
        self.unseenComments = try container.decodeIfPresent(Int.self, forKey: .unseenComments)
    }
}
