//
//  ForumModels.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Domain types for the Stud.IP forum (new since Stud.IP 6.1).
//
//  Hierarchy on the server: course -> category -> topic -> discussion
//  (thread) -> posting. The app shows a course's discussions as one flat
//  list, so only discussions and postings have a type here. Both carry the
//  institution slug (`orgId`, tenant isolation); the key is `(id, orgId)`,
//  like the other domain types.
//
//  Rendered HTML bodies are XSS-sanitized before persistence (see
//  HtmlBodySanitizer); raw server markup is never persisted. Unread counts
//  and activity timestamps come straight from the server (resource meta), so
//  no local read state is kept.
//

import Foundation

// MARK: - Author

/// A forum author (the `forum-members` DTO the server serves for bylines).
public struct ForumAuthor: Hashable, Sendable, Codable, Identifiable {
    /// Stud.IP user ID.
    public let id: String
    /// Formatted display name.
    public let name: String
    /// Avatar image URL, if any.
    public let avatarUrl: String?

    /// Creates an author.
    public init(id: String, name: String, avatarUrl: String? = nil) {
        self.id = id
        self.name = name
        self.avatarUrl = avatarUrl
    }
}

// MARK: - Discussion type

/// An instance-wide, Discourse-style discussion category.
public struct ForumDiscussionType: Hashable, Sendable, Codable, Identifiable {
    /// Type ID.
    public let id: String
    /// Display name (e.g. "Fragen").
    public let name: String
    /// Stud.IP icon name (e.g. `question`), if any.
    public let icon: String?

    /// Creates a discussion type.
    public init(id: String, name: String, icon: String? = nil) {
        self.id = id
        self.name = name
        self.icon = icon
    }
}

// MARK: - Discussion

/// A forum discussion: the thread itself.
public struct ForumDiscussion: Hashable, Sendable, Codable, Identifiable {
    /// Discussion ID.
    public let id: String
    /// Institution slug (tenant isolation).
    public let orgId: String
    /// Course the forum belongs to.
    public let courseId: String
    /// Parent topic, if known.
    public let topicId: String?
    /// Thread title.
    public let title: String
    /// Pinned to the top of its topic.
    public let isSticky: Bool
    /// Whether the discussion is closed (no further replies).
    public let isClosed: Bool
    /// Who opened the discussion, taken from its opening posting. `nil`
    /// until that posting was read on this device, and for good when it is
    /// anonymous.
    public let author: ForumAuthor?
    /// Discussion type (name + icon), resolved when available.
    public let discussionType: ForumDiscussionType?
    /// Number of postings in the discussion.
    public let postingsCount: Int
    /// Postings not yet read by the current user.
    public let unreadPostingsCount: Int
    /// Timestamp of the most recent posting, for activity sorting.
    public let recentActivity: Date?
    /// Creation timestamp.
    public let mkdate: Date
    /// Last modification timestamp. Used for sorting and delta sync.
    public let chdate: Date
    /// The signed-in person wrote in it, also anonymously. Known once the
    /// overview of all forums was read.
    public let isMine: Bool
    /// The person subscribed to it or to its topic. Known like ``isMine``.
    public let isSubscribed: Bool

    /// Creates a discussion.
    public init(
        id: String,
        orgId: String,
        courseId: String,
        topicId: String?,
        title: String,
        isSticky: Bool,
        isClosed: Bool,
        author: ForumAuthor? = nil,
        discussionType: ForumDiscussionType? = nil,
        postingsCount: Int,
        unreadPostingsCount: Int,
        recentActivity: Date? = nil,
        mkdate: Date,
        chdate: Date,
        isMine: Bool = false,
        isSubscribed: Bool = false
    ) {
        self.id = id
        self.orgId = orgId
        self.courseId = courseId
        self.topicId = topicId
        self.title = title
        self.isSticky = isSticky
        self.isClosed = isClosed
        self.author = author
        self.discussionType = discussionType
        self.postingsCount = postingsCount
        self.unreadPostingsCount = unreadPostingsCount
        self.recentActivity = recentActivity
        self.mkdate = mkdate
        self.chdate = chdate
        self.isMine = isMine
        self.isSubscribed = isSubscribed
    }

    /// The timestamp to sort a discussion list by: last activity, else change.
    public var sortDate: Date {
        self.recentActivity ?? self.chdate
    }

    /// The same discussion with another author.
    public func with(author: ForumAuthor?) -> ForumDiscussion {
        self.with(author: author, isMine: self.isMine, isSubscribed: self.isSubscribed)
    }

    /// The same discussion with other marks for the signed-in person.
    public func with(isMine: Bool, isSubscribed: Bool) -> ForumDiscussion {
        self.with(author: self.author, isMine: isMine, isSubscribed: isSubscribed)
    }

    private func with(author: ForumAuthor?, isMine: Bool, isSubscribed: Bool) -> ForumDiscussion {
        ForumDiscussion(
            id: self.id,
            orgId: self.orgId,
            courseId: self.courseId,
            topicId: self.topicId,
            title: self.title,
            isSticky: self.isSticky,
            isClosed: self.isClosed,
            author: author,
            discussionType: self.discussionType,
            postingsCount: self.postingsCount,
            unreadPostingsCount: self.unreadPostingsCount,
            recentActivity: self.recentActivity,
            mkdate: self.mkdate,
            chdate: self.chdate,
            isMine: isMine,
            isSubscribed: isSubscribed
        )
    }

    /// Builds a discussion from its resource and the course it was fetched for.
    /// `author` and `discussionType` are resolved by the caller from the
    /// document's `included` resources when present.
    public static func from(
        resource: ForumDiscussionResource,
        orgId: String,
        courseId: String,
        author: ForumAuthor? = nil,
        discussionType: ForumDiscussionType? = nil
    ) -> ForumDiscussion {
        ForumDiscussion(
            id: resource.id,
            orgId: orgId,
            courseId: courseId,
            topicId: resource.topicId,
            title: resource.title,
            isSticky: resource.sticky,
            isClosed: resource.closedAt != nil,
            author: author,
            discussionType: discussionType,
            postingsCount: resource.postingsCount,
            unreadPostingsCount: resource.unreadPostingsCount,
            recentActivity: resource.recentActivity,
            mkdate: resource.mkdate,
            chdate: resource.chdate
        )
    }
}

// MARK: - Reaction emojis

/// The reaction emojis a forum offers.
///
/// The server validates a reaction against its own `ReactionEmoji` set and
/// publishes it as `reaction-emojis` in `forum-configs`. These are that
/// set's defaults, used for the reaction picker until a configs fetch refines
/// them; a custom instance set would differ and is a later enhancement.
public enum ForumReactions {
    /// Default emoji set, in the server's order.
    public static let defaultEmojis: [String] = ["👍", "👎", "🚀", "😀", "😎", "😕", "♥", "🎉"]
}

// MARK: - Reaction

/// One emoji a user placed on a posting.
///
/// The server keeps at most one reaction per `(posting, user, emoji)` and
/// returns the reaction's `id`, which is needed to remove it again. The
/// `userId` lets the UI tell the current user's own reactions apart (to
/// toggle them) from everyone else's.
public struct ForumReaction: Hashable, Sendable, Codable, Identifiable {
    /// Reaction ID (used for removal).
    public let id: String
    /// Institution slug (tenant isolation).
    public let orgId: String
    /// Posting the reaction belongs to.
    public let postingId: String
    /// The emoji placed.
    public let emoji: String
    /// User who reacted, if known.
    public let userId: String?

    /// Creates a reaction.
    public init(id: String, orgId: String, postingId: String, emoji: String, userId: String? = nil) {
        self.id = id
        self.orgId = orgId
        self.postingId = postingId
        self.emoji = emoji
        self.userId = userId
    }

    /// Builds a reaction from its resource.
    public static func from(resource: ForumPostingReactionResource, orgId: String, postingId: String) -> ForumReaction {
        ForumReaction(
            id: resource.id,
            orgId: orgId,
            postingId: resource.postingId ?? postingId,
            emoji: resource.emoji,
            userId: resource.userId
        )
    }
}

/// An emoji with how many placed it and whether the current user did.
/// Derived from a posting's reactions for the reaction bar in the UI.
public struct ForumReactionTally: Hashable, Sendable, Identifiable {
    /// The emoji – also the identity within one posting.
    public let emoji: String
    /// Number of users who placed this emoji.
    public let count: Int
    /// Whether the current user placed it (chip appears selected).
    public let mine: Bool

    public var id: String {
        self.emoji
    }

    public init(emoji: String, count: Int, mine: Bool) {
        self.emoji = emoji
        self.count = count
        self.mine = mine
    }
}

// MARK: - Posting

/// A forum posting: a single message within a discussion.
public struct ForumPosting: Hashable, Sendable, Codable, Identifiable {
    /// Posting ID.
    public let id: String
    /// Institution slug (tenant isolation).
    public let orgId: String
    /// Discussion the posting belongs to.
    public let discussionId: String
    /// Parent posting, for nested replies.
    public let parentId: String?
    /// XSS-sanitized HTML body – safe for `WKWebView` rendering.
    public let bodyHtml: String
    /// Plain-text fallback for VoiceOver, Spotlight and list snippets.
    public let bodyPlain: String
    /// Posted anonymously.
    public let isAnonymous: Bool
    /// Author, resolved from the included member when available. On an
    /// anonymous posting only the person's own id, never a name.
    public let author: ForumAuthor?
    /// Reactions placed on this posting, resolved from the posting stream.
    public let reactions: [ForumReaction]
    /// Creation timestamp. Primary sort key within a discussion.
    public let mkdate: Date
    /// Last edit timestamp.
    public let chdate: Date

    /// Creates a posting.
    public init(
        id: String,
        orgId: String,
        discussionId: String,
        parentId: String? = nil,
        bodyHtml: String,
        bodyPlain: String,
        isAnonymous: Bool,
        author: ForumAuthor? = nil,
        reactions: [ForumReaction] = [],
        mkdate: Date,
        chdate: Date
    ) {
        self.id = id
        self.orgId = orgId
        self.discussionId = discussionId
        self.parentId = parentId
        self.bodyHtml = bodyHtml
        self.bodyPlain = bodyPlain
        self.isAnonymous = isAnonymous
        self.author = author
        self.reactions = reactions
        self.mkdate = mkdate
        self.chdate = chdate
    }

    /// Reactions folded into one tally per emoji, ordered by the emoji's
    /// first appearance, with count and the current user's own reaction.
    /// - Parameters:
    ///   - currentUserId: the signed-in user, to mark `mine`.
    ///   - hiddenUserIds: people whose reactions are left out.
    public func reactionTallies(
        currentUserId: String?,
        hiddenUserIds: Set<String> = []
    ) -> [ForumReactionTally] {
        var order: [String] = []
        var counts: [String: Int] = [:]
        var mine: Set<String> = []
        for reaction in self.reactions {
            let isMine = reaction.userId != nil && reaction.userId == currentUserId
            if isMine == false, let userId = reaction.userId, hiddenUserIds.contains(userId) { continue }
            if counts[reaction.emoji] == nil { order.append(reaction.emoji) }
            counts[reaction.emoji, default: 0] += 1
            if isMine { mine.insert(reaction.emoji) }
        }
        return order.map { emoji in
            ForumReactionTally(emoji: emoji, count: counts[emoji] ?? 0, mine: mine.contains(emoji))
        }
    }

    /// Whether a person in `hiddenUserIds` wrote this posting. Never `true`
    /// for an anonymous posting: its disappearance would tell who wrote it.
    public func isWritten(byAnyOf hiddenUserIds: Set<String>, currentUserId: String?) -> Bool {
        guard self.isAnonymous == false, let authorId = self.author?.id, authorId != currentUserId else {
            return false
        }
        return hiddenUserIds.contains(authorId)
    }

    /// The same posting with other reactions.
    public func with(reactions: [ForumReaction]) -> ForumPosting {
        ForumPosting(
            id: self.id,
            orgId: self.orgId,
            discussionId: self.discussionId,
            parentId: self.parentId,
            bodyHtml: self.bodyHtml,
            bodyPlain: self.bodyPlain,
            isAnonymous: self.isAnonymous,
            author: self.author,
            reactions: reactions,
            mkdate: self.mkdate,
            chdate: self.chdate
        )
    }

    /// Builds a posting from its resource. The server already renders the
    /// body (`content-html`); it is sanitized again before persistence.
    ///
    /// The server tells people their own name and id on their own anonymous
    /// postings. Only the id is kept there, so no later step – the cache, a
    /// quote, the export – can pass the name on.
    ///
    /// `reactions` are resolved by the caller from the document's `included`.
    public static func from(
        resource: ForumPostingResource,
        orgId: String,
        discussionId: String,
        author: ForumAuthor? = nil,
        reactions: [ForumReaction] = []
    ) -> ForumPosting {
        ForumPosting(
            id: resource.id,
            orgId: orgId,
            discussionId: resource.discussionId ?? discussionId,
            parentId: resource.parentId,
            bodyHtml: HtmlBodySanitizer.sanitize(resource.contentHtml),
            bodyPlain: HtmlBodySanitizer.plainText(resource.contentHtml),
            isAnonymous: resource.anonymous,
            author: resource.anonymous ? author.map { ForumAuthor(id: $0.id, name: "") } : author,
            reactions: reactions,
            mkdate: resource.mkdate,
            chdate: resource.chdate
        )
    }
}
