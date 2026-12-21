//
//  ForumPostingReactionResource.swift
//  StudIpCore / JsonApi / Resources
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  JSON:API type `forum-posting-reactions`, incoming representation.
//
//  A reaction is one emoji a user placed on a posting. The server enforces
//  one reaction per (posting, user, emoji) and serves the allowed emoji set
//  via `forum-configs` (`reaction-emojis`). Reactions arrive either as the
//  `reactions` include of a posting stream or as the body of a create
//  response (`POST /forum-posting-reactions`); both are decoded here.
//

import Foundation

/// Incoming JSON:API resource for a reaction (`type = "forum-posting-reactions"`).
public struct ForumPostingReactionResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "forum-posting-reactions"

    /// Reaction ID (needed to remove it again via DELETE).
    public let id: String
    /// The emoji that was placed.
    public let emoji: String
    /// Posting the reaction belongs to (`posting` relationship).
    public let postingId: String?
    /// User who reacted (`user` relationship).
    public let userId: String?

    enum CodingKeys: String, CodingKey {
        case id
        case emoji
        case postingId = "posting-id"
        case userId = "user-id"
    }

    /// Decodes the reaction, tolerating a missing emoji (never expected).
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.emoji = try container.decodeIfPresent(String.self, forKey: .emoji) ?? ""
        self.postingId = try container.decodeIfPresent(String.self, forKey: .postingId)
        self.userId = try container.decodeIfPresent(String.self, forKey: .userId)
    }
}
