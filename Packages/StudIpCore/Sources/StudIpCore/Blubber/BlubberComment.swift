//
// BlubberComment.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// One message inside a Blubber channel. Persisted locally with a bounded
// retention (see BlubberChannelSyncEngine.retain); the body is sanitised
// once at write time, never re-parsed while scrolling.
//

import Foundation

/// A message in a Blubber channel. Key: `(id, orgId)`.
public struct BlubberComment: Hashable, Sendable, Codable, Identifiable {
    /// JSON:API `id` of the comment.
    public let id: String
    /// Slug of the institution (tenant isolation).
    public let orgId: String
    /// Channel the comment belongs to.
    public let threadId: String
    /// Author user ID; `nil` for an external contact.
    public let authorId: String?
    /// Author display name resolved from `include=author`.
    public let authorName: String?
    /// Sanitised HTML body without Stud.IP's wrapper.
    public let bodyHtml: String
    /// Plain-text fallback for VoiceOver, previews and the duplicate check.
    public let bodyPlain: String
    /// Raw Stud.IP markup, kept only to pre-fill the editor.
    public let contentRaw: String
    /// Whether the current user may edit or delete the comment.
    public let isWritable: Bool
    /// Creation timestamp – the timeline key.
    public let mkdate: Date
    /// Last edit timestamp; equals `mkdate` when never edited.
    public let chdate: Date
    /// Author avatar from `include=author` (`meta.avatar.medium`).
    public let authorAvatarURL: URL?

    /// Creates a comment.
    public init(
        id: String,
        orgId: String,
        threadId: String,
        authorId: String?,
        authorName: String?,
        bodyHtml: String,
        bodyPlain: String,
        contentRaw: String,
        isWritable: Bool,
        mkdate: Date,
        chdate: Date,
        authorAvatarURL: URL? = nil
    ) {
        self.id = id
        self.orgId = orgId
        self.threadId = threadId
        self.authorId = authorId
        self.authorName = authorName
        self.bodyHtml = bodyHtml
        self.bodyPlain = bodyPlain
        self.contentRaw = contentRaw
        self.isWritable = isWritable
        self.mkdate = mkdate
        self.chdate = chdate
        self.authorAvatarURL = authorAvatarURL
    }
}

public extension Sequence<BlubberComment> {
    /// Timeline order `(mkdate, id)` – Stud.IP only sorts by `mkdate`, the
    /// ID breaks ties so a reload never reshuffles the list.
    func sortedByTimeline() -> [BlubberComment] {
        self.sorted { lhs, rhs in
            lhs.mkdate == rhs.mkdate ? lhs.id < rhs.id : lhs.mkdate < rhs.mkdate
        }
    }
}

public extension BlubberComment {
    /// Maps a decoded resource into the domain type.
    static func from(
        _ resource: BlubberCommentResource,
        orgId: String,
        threadId: String,
        authorNames: [String: String],
        authorAvatars: [String: URL] = [:]
    ) -> BlubberComment {
        let body = BlubberMarkup.body(fromContentHtml: resource.contentHtml) ?? ""
        return BlubberComment(
            id: resource.id,
            orgId: orgId,
            threadId: resource.threadId ?? threadId,
            authorId: resource.authorId,
            authorName: resource.authorId.flatMap { authorNames[$0] },
            bodyHtml: body,
            bodyPlain: HtmlBodySanitizer.plainText(body),
            contentRaw: resource.content,
            isWritable: resource.isWritable,
            mkdate: resource.mkdate,
            chdate: resource.chdate,
            authorAvatarURL: resource.authorId.flatMap { authorAvatars[$0] }
        )
    }

    /// `users` from a document's `included` member as `id → avatar URL`
    /// (the `medium` rendition; enough for a 28 pt circle at 3×).
    static func authorAvatars(from included: [AnyJsonApiResource]) -> [String: URL] {
        var avatars: [String: URL] = [:]
        for resource in included where resource.type == "users" {
            guard
                case let .object(avatar)? = resource.rawMeta?["avatar"],
                case let .string(raw)? = avatar["medium"] ?? avatar["small"],
                let url = URL(string: raw)
            else { continue }
            avatars[resource.id] = url
        }
        return avatars
    }

    /// `users` from a document's `included` member as `id → formatted-name`.
    static func authorNames(from included: [AnyJsonApiResource]) -> [String: String] {
        var names: [String: String] = [:]
        for resource in included where resource.type == "users" {
            if case let .string(name)? = resource.rawAttributes["formatted-name"] {
                names[resource.id] = name
            }
        }
        return names
    }
}
