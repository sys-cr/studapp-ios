//
//  ForumDiscussionResource.swift
//  StudIpCore / JsonApi / Resources
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  JSON:API type `forum-discussions`, incoming representation.
//
//  A discussion is the thread itself: a title, flags (sticky, closed), an
//  optional discussion type, and the postings underneath it.
//
//  The `user` relationship is left out on purpose: it names the person who
//  opened the discussion even when the opening posting is anonymous. Whose
//  discussion it is follows from the opening posting instead.
//

import Foundation

/// Incoming JSON:API resource for a forum discussion (`type = "forum-discussions"`).
public struct ForumDiscussionResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "forum-discussions"

    /// Discussion ID.
    public let id: String
    /// Thread title.
    public let title: String
    /// Pinned to the top of its topic.
    public let sticky: Bool
    /// When the discussion was closed, if it is.
    public let closedAt: Date?
    /// Creation timestamp.
    public let mkdate: Date
    /// Last modification timestamp.
    public let chdate: Date

    /// Parent topic from the `topic` relationship.
    public let topicId: String?
    /// Discussion type from the `discussion-type` relationship.
    public let discussionTypeId: String?

    /// Resource meta: number of postings in the discussion.
    public let postingsCount: Int
    /// Resource meta: postings not yet read by the current user.
    public let unreadPostingsCount: Int
    /// Resource meta: timestamp of the most recent posting, if any.
    public let recentActivity: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case sticky
        case closedAt = "closed-at"
        case mkdate
        case chdate
        case topicId = "topic-id"
        case discussionTypeId = "discussion-type-id"
        case postingsCount = "meta-postings-count"
        case unreadPostingsCount = "meta-unread-postings-count"
        case recentActivity = "meta-recent-activity"
    }

    /// Decodes the discussion, tolerating missing / null attributes except `id`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.sticky = try container.decodeIfPresent(Bool.self, forKey: .sticky) ?? false
        self.closedAt = try container.decodeIfPresent(Date.self, forKey: .closedAt)
        self.mkdate = try container.decodeIfPresent(Date.self, forKey: .mkdate) ?? .distantPast
        self.chdate = try container.decodeIfPresent(Date.self, forKey: .chdate) ?? .distantPast
        self.topicId = try container.decodeIfPresent(String.self, forKey: .topicId)
        self.discussionTypeId = try container.decodeIfPresent(String.self, forKey: .discussionTypeId)
        self.postingsCount = try container.decodeIfPresent(Int.self, forKey: .postingsCount) ?? 0
        self.unreadPostingsCount = try container.decodeIfPresent(Int.self, forKey: .unreadPostingsCount) ?? 0
        self.recentActivity = try ForumDateParsing.date(from: container.decodeIfPresent(
            String.self,
            forKey: .recentActivity
        ))
    }
}

/// Reads the optional `recent-activity` string, which the server sends as
/// ISO-8601 or as "" when absent.
enum ForumDateParsing {
    private static let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let fractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    /// Parses an ISO-8601 timestamp, returning `nil` for `nil` or empty input.
    static func date(from string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        return self.formatter.date(from: string) ?? self.fractionalFormatter.date(from: string)
    }
}
