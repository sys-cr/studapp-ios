//
// BlubberCommentResource.swift
// StudIpCore / JsonApi / Resources
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// JSON:API type `blubber-comments`. Author and thread arrive as
// relationships (flattened to `author-id` / `thread-id`).
//

import Foundation

/// Incoming JSON:API resource for a Blubber comment.
public struct BlubberCommentResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "blubber-comments"
    /// Fields the app requests for comments.
    public static let sparseFields = ["content", "content-html", "is-writable", "mkdate", "chdate", "author", "thread"]
    /// Fields the app requests for included authors.
    public static let authorFields = ["formatted-name"]

    /// Comment ID.
    public let id: String
    /// Raw Stud.IP markup.
    public let content: String
    /// Rendered HTML.
    public let contentHtml: String
    /// May the current user edit or delete.
    public let isWritable: Bool
    /// Creation timestamp.
    public let mkdate: Date
    /// Last edit timestamp.
    public let chdate: Date
    /// Author from the `author` relationship.
    public let authorId: String?
    /// Channel from the `thread` relationship.
    public let threadId: String?

    enum CodingKeys: String, CodingKey {
        case id
        case content
        case contentHtml = "content-html"
        case isWritable = "is-writable"
        case mkdate
        case chdate
        case authorId = "author-id"
        case threadId = "thread-id"
    }

    /// Whether `error` is the server refusing the requested `sort` field.
    public static func isSortRejection(_ error: JsonApiError) -> Bool {
        error.status == 400 && "\(error.title ?? "") \(error.detail ?? "")".localizedCaseInsensitiveContains("sort")
    }
}
