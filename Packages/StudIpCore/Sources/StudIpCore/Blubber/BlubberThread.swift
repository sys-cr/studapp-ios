//
// BlubberThread.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// A Blubber thread is a *channel*, not a post: private chats, one channel
// per course or institute, and the public stream. Its messages are the
// `blubber-comments` underneath.
//
// The read marker is client-local (`localVisitedAt`): Stud.IP 6.2 accepts
// `PATCH visited-at` but never reads it back, so the server's
// `unseen-comments` only serves as the first value before a channel was
// opened in the app.
//

import Foundation

/// Where a Blubber channel lives (wire value of `context-type`).
public enum BlubberContextType: String, Sendable, Codable, CaseIterable {
    case `public`
    case `private`
    case course
    case institute
}

/// A Blubber channel. Key: `(id, orgId)`.
public struct BlubberThread: Hashable, Sendable, Codable, Identifiable {
    /// ID of the one institution-wide public stream; every other public
    /// thread is a channel someone opened inside that stream.
    public static let globalStreamId = "global"

    /// JSON:API `id` of the thread.
    public let id: String
    /// Slug of the institution (tenant isolation).
    public let orgId: String
    /// Kind of channel.
    public let contextType: BlubberContextType
    /// Course or institute ID for `.course` / `.institute`; `nil` otherwise.
    public let contextId: String?
    /// Display name as rendered by Stud.IP.
    public let name: String
    /// Sanitised opening post, `nil` for a plain channel.
    public let bodyHtml: String?
    /// Whether the current user may comment.
    public let isCommentable: Bool
    /// Whether the current user may edit the opening post.
    public let isWritable: Bool
    /// Whether the current user follows the channel.
    public let isFollowed: Bool
    /// `mkdate` of the newest comment; `nil` for an empty channel.
    public let latestActivity: Date?
    /// Creation timestamp.
    public let mkdate: Date
    /// Last change timestamp.
    public let chdate: Date
    /// Server-side unread count at fetch time; first value only.
    public let serverUnseenCount: Int?
    /// Client-local read marker: newest `mkdate` the user has seen.
    public let localVisitedAt: Date?

    /// Creates a thread.
    public init(
        id: String,
        orgId: String,
        contextType: BlubberContextType,
        contextId: String?,
        name: String,
        bodyHtml: String?,
        isCommentable: Bool,
        isWritable: Bool,
        isFollowed: Bool,
        latestActivity: Date?,
        mkdate: Date,
        chdate: Date,
        serverUnseenCount: Int?,
        localVisitedAt: Date?
    ) {
        self.id = id
        self.orgId = orgId
        self.contextType = contextType
        self.contextId = contextId
        self.name = name
        self.bodyHtml = bodyHtml
        self.isCommentable = isCommentable
        self.isWritable = isWritable
        self.isFollowed = isFollowed
        self.latestActivity = latestActivity
        self.mkdate = mkdate
        self.chdate = chdate
        self.serverUnseenCount = serverUnseenCount
        self.localVisitedAt = localVisitedAt
    }
}

public extension BlubberThread {
    /// Maps a decoded resource into the domain type.
    ///
    /// Stud.IP renders `date('c', null)` – the Unix epoch – as
    /// `latest-activity` of a channel without comments; that reads as `nil`.
    static func from(_ resource: BlubberThreadResource, orgId: String, localVisitedAt: Date?) -> BlubberThread {
        BlubberThread(
            id: resource.id,
            orgId: orgId,
            contextType: BlubberContextType(rawValue: resource.contextType) ?? .public,
            contextId: resource.contextId,
            name: resource.name,
            bodyHtml: BlubberMarkup.body(fromContentHtml: resource.contentHtml),
            isCommentable: resource.isCommentable,
            isWritable: resource.isWritable,
            isFollowed: resource.isFollowed,
            latestActivity: resource.latestActivity.flatMap { $0 > Self.epochGuard ? $0 : nil },
            mkdate: resource.mkdate,
            chdate: resource.chdate,
            serverUnseenCount: resource.unseenComments,
            localVisitedAt: localVisitedAt
        )
    }

    /// Anything at or before 1971 is Stud.IP's rendering of "no date".
    private static let epochGuard = Date(timeIntervalSince1970: 366 * 86_400)
}
