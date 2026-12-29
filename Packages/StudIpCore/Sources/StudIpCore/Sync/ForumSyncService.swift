//
//  ForumSyncService.swift
//  StudIpCore / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Fetches the forum of one course and writes it to the local cache.
//
//  Discourse-style: the course's discussions as one flat list, a
//  discussion's postings, and posting a reply.
//
//  Authors are resolved only in the posting stream, via `?include=author`
//  (the lightweight `forum-members` resource). The discussion list does not
//  ask who opened a discussion: its `user` relationship names that person
//  even when the opening posting is anonymous. The name comes from the
//  opening posting once it was read, and stays with the discussion then.
//
//  Errors propagate so the view model can tell a real failure (show an
//  error) from a forum the API does not offer: HTTP 403 on the read routes
//  of a stock 6.2 / 6.3 install or after losing access, 404 before Stud.IP
//  6.1. The cached copy goes in both cases – whoever may no longer read a
//  forum does not keep reading it here – and the UI offers the web forum.
//
//  Closure-wrap pattern like the other sync services: the service only knows
//  `JsonApiClient` from `StudIpCore`, keeping the module platform-neutral.
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// Syncs a course forum (discussions, postings) and posts replies.
public actor ForumSyncService {
    private let clientProvider: @Sendable (String) async throws -> JsonApiClient
    private let discussionRepository: any ForumDiscussionRepository
    private let postingRepository: any ForumPostingRepository
    private let sessionEpoch: SessionEpoch

    /// Requests in flight, each with the way to stop it and wait for its end.
    private var running: [UUID: @Sendable () async -> Void] = [:]

    private static let logger = Logger(subsystem: "de.studapp2.open", category: "core.sync.forum")

    /// Creates the service.
    public init(
        clientProvider: @Sendable @escaping (String) async throws -> JsonApiClient,
        discussionRepository: any ForumDiscussionRepository,
        postingRepository: any ForumPostingRepository,
        sessionEpoch: SessionEpoch = .shared
    ) {
        self.clientProvider = clientProvider
        self.discussionRepository = discussionRepository
        self.postingRepository = postingRepository
        self.sessionEpoch = sessionEpoch
    }

    // MARK: - Read

    /// Pulls all discussions of a course and reconciles them into the cache.
    /// Throws on failure so the caller can show an error or fall back to web.
    public func syncDiscussions(courseId: String, orgId: String) async throws {
        try await self.tracked { try await self.pullDiscussions(courseId: courseId, orgId: orgId, withMarks: false) }
    }

    /// Like ``syncDiscussions(courseId:orgId:)``, and notes in which
    /// discussions the person wrote and which they subscribed to. A mark the
    /// server does not tell right now stays as it was.
    public func syncMarkedDiscussions(courseId: String, orgId: String) async throws {
        try await self.tracked { try await self.pullDiscussions(courseId: courseId, orgId: orgId, withMarks: true) }
    }

    private func pullDiscussions(courseId: String, orgId: String, withMarks: Bool) async throws {
        let epoch = self.sessionEpoch.current
        let client = try await self.clientProvider(orgId)
        let resources: [ForumDiscussionResource]
        let included: [AnyJsonApiResource]
        do {
            (resources, included) = try await client.fetchAllPages(
                ForumDiscussionResource.self,
                at: "courses/\(courseId)/forum-discussions",
                includes: ["discussion-type"]
            )
        } catch let error as JsonApiError where error.isForumUnavailable {
            try self.sessionEpoch.check(epoch)
            try? await self.store([], courseId: courseId, orgId: orgId)
            throw error
        }
        // An empty forum has nothing to mark, so it costs one request.
        let marks = withMarks && resources.isEmpty == false
            ? await Marks.fetch(courseId: courseId, discussions: resources, client: client)
            : Marks()
        let cached = await (try? self.discussionRepository.all(forCourseId: courseId, orgId: orgId)) ?? []
        let known = Dictionary(cached.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let types = Self.discussionTypes(from: included)
        let domain = resources.map { resource in
            ForumDiscussion.from(
                resource: resource,
                orgId: orgId,
                courseId: courseId,
                author: known[resource.id]?.author,
                discussionType: resource.discussionTypeId.flatMap { types[$0] }
            ).with(
                isMine: marks.mine?.contains(resource.id) ?? known[resource.id]?.isMine ?? false,
                isSubscribed: marks.subscribed?.contains(resource.id) ?? known[resource.id]?.isSubscribed ?? false
            )
        }
        try self.sessionEpoch.check(epoch)
        try await self.store(domain, courseId: courseId, orgId: orgId)
        Self.logger.info(
            "Forum discussions synced: orgId=\(orgId, privacy: .private(mask: .hash)) count=\(domain.count, privacy: .public)"
        )
    }

    /// Writes the course's complete list and drops the postings of every
    /// discussion that is no longer part of it.
    private func store(_ discussions: [ForumDiscussion], courseId: String, orgId: String) async throws {
        let before = await (try? self.discussionRepository.all(forCourseId: courseId, orgId: orgId)) ?? []
        try await self.discussionRepository.reconcile(discussions, courseId: courseId, orgId: orgId)
        for id in Set(before.map(\.id)).subtracting(discussions.map(\.id)) {
            try await self.postingRepository.reconcile([], discussionId: id, orgId: orgId)
        }
    }

    /// Pulls all postings of a discussion and reconciles them into the cache.
    /// Authors and reactions are resolved from the one compound response.
    public func syncPostings(discussionId: String, orgId: String) async throws {
        try await self.tracked { try await self.pullPostings(discussionId: discussionId, orgId: orgId) }
    }

    private func pullPostings(discussionId: String, orgId: String) async throws {
        let epoch = self.sessionEpoch.current
        let client = try await self.clientProvider(orgId)
        let resources: [ForumPostingResource]
        let included: [AnyJsonApiResource]
        do {
            (resources, included) = try await client.fetchAllPages(
                ForumPostingResource.self,
                at: "forum-discussions/\(discussionId)/postings",
                includes: ["author", "reactions"]
            )
        } catch let error as JsonApiError where error.isForumUnavailable {
            try self.sessionEpoch.check(epoch)
            try? await self.postingRepository.reconcile([], discussionId: discussionId, orgId: orgId)
            throw error
        }
        let authors = Self.authors(from: included)
        let reactionsByPosting = Self.reactions(from: included, orgId: orgId)
        let domain = resources.map { resource in
            ForumPosting.from(
                resource: resource,
                orgId: orgId,
                discussionId: discussionId,
                author: resource.authorId.flatMap { authors[$0] },
                reactions: reactionsByPosting[resource.id] ?? []
            )
        }
        try self.sessionEpoch.check(epoch)
        try await self.postingRepository.reconcile(domain, discussionId: discussionId, orgId: orgId)
        try await self.rememberAuthor(of: discussionId, openedBy: domain.min { $0.mkdate < $1.mkdate }, orgId: orgId)
        Self.logger.info(
            "Forum postings synced: discussion=\(discussionId, privacy: .private(mask: .hash)) count=\(domain.count, privacy: .public)"
        )
    }

    /// Notes who opened the discussion, for the list and its search. An
    /// anonymous opening posting names nobody.
    private func rememberAuthor(of discussionId: String, openedBy posting: ForumPosting?, orgId: String) async throws {
        guard let posting, let discussion = try await self.discussionRepository.find(id: discussionId, orgId: orgId)
        else { return }
        let author = posting.isAnonymous ? nil : posting.author
        guard discussion.author != author else { return }
        try await self.discussionRepository.upsertAll([discussion.with(author: author)])
    }

    // MARK: - Write

    /// Posts a reply into a discussion and upserts the created posting.
    /// Posting also subscribes the author server-side (Stud.IP behaviour).
    ///
    /// Throws only when the posting itself failed or its answer got lost. A
    /// failure to store the answer locally is logged: the posting exists.
    /// - Parameters:
    ///   - discussionId: the discussion the reply goes to.
    ///   - orgId: the organisation of the session.
    ///   - content: the reply body as HTML (see `ForumMarkup`); when quoting,
    ///       the caller has already prepended the blockquote.
    ///   - parentId: the quoted / replied-to posting, set as the parent
    ///       `posting` relationship so the thread structure is preserved.
    /// - Returns: the created posting as the server stored it.
    @discardableResult
    public func reply(
        discussionId: String,
        content: String,
        parentId: String? = nil,
        orgId: String
    ) async throws -> ForumPosting {
        try await self.tracked(cancelsWithCaller: false) {
            try await self.postReply(discussionId: discussionId, content: content, parentId: parentId, orgId: orgId)
        }
    }

    private func postReply(
        discussionId: String,
        content: String,
        parentId: String?,
        orgId: String
    ) async throws -> ForumPosting {
        let epoch = self.sessionEpoch.current
        let client = try await self.clientProvider(orgId)
        var relationships: [String: JsonApiRelationship] = [
            "discussion": .toOne(type: ForumDiscussionResource.type, id: discussionId)
        ]
        if let parentId {
            relationships["posting"] = .toOne(type: ForumPostingResource.type, id: parentId)
        }
        let body = JsonApiWriteBody(
            type: ForumPostingResource.type,
            attributes: ["content": .string(content), "anonymous": .boolean(false)],
            relationships: relationships
        )
        let document = try await client.post(ForumPostingResource.self, body: body, at: "forum-postings")
        guard case let .single(resource) = document.data else {
            throw JsonApiError(status: 500, title: "Unexpected reply response")
        }
        let posting = await ForumPosting.from(
            resource: resource,
            orgId: orgId,
            discussionId: discussionId,
            author: self.ownAuthor(client: client, discussionId: discussionId, orgId: orgId)
        )
        if self.sessionEpoch.isCurrent(epoch) {
            do {
                try await self.postingRepository.upsertAll([posting])
            } catch {
                Self.logger.error("Sent reply not cached: \(error.localizedDescription, privacy: .public)")
            }
        }
        return posting
    }

    /// The signed-in person as an author. The answer to a new posting names
    /// no author; the name is known if the person posted here before.
    private func ownAuthor(client: JsonApiClient, discussionId: String, orgId: String) async -> ForumAuthor? {
        guard let userId = try? await client.currentUserId() else { return nil }
        let cached = await (try? self.postingRepository.forDiscussion(discussionId, orgId: orgId)) ?? []
        return cached.last { $0.author?.id == userId && $0.isAnonymous == false }?.author
            ?? ForumAuthor(id: userId, name: "")
    }

    /// Places an emoji reaction on a posting. The server is idempotent per
    /// `(posting, user, emoji)` and returns the existing reaction if any.
    /// Fresh counts come from a follow-up `syncPostings`.
    /// - Returns: the created (or existing) reaction.
    @discardableResult
    public func react(postingId: String, emoji: String, orgId: String) async throws -> ForumReaction {
        try await self.tracked(cancelsWithCaller: false) {
            try await self.postReaction(postingId: postingId, emoji: emoji, orgId: orgId)
        }
    }

    private func postReaction(postingId: String, emoji: String, orgId: String) async throws -> ForumReaction {
        let client = try await self.clientProvider(orgId)
        let body = JsonApiWriteBody(
            type: ForumPostingReactionResource.type,
            attributes: ["emoji": .string(emoji)],
            relationships: ["posting": .toOne(type: ForumPostingResource.type, id: postingId)]
        )
        let document = try await client.post(
            ForumPostingReactionResource.self,
            body: body,
            at: "forum-posting-reactions"
        )
        guard case let .single(resource) = document.data else {
            throw JsonApiError(status: 500, title: "Unexpected reaction response")
        }
        return ForumReaction.from(resource: resource, orgId: orgId, postingId: postingId)
    }

    /// Removes a reaction the current user placed, by its reaction ID.
    public func removeReaction(id: String, orgId: String) async throws {
        try await self.tracked(cancelsWithCaller: false) {
            let client = try await self.clientProvider(orgId)
            try await client.delete(at: "forum-posting-reactions/\(id)")
        }
    }

    /// The signed-in user's ID, so the reaction bar can tell the current
    /// user's own reactions apart from everyone else's.
    public func currentUserId(orgId: String) async throws -> String {
        let client = try await self.clientProvider(orgId)
        return try await client.currentUserId()
    }

    // MARK: - Included resolution

    /// JSON:API type of an author, the lightweight member record.
    private static let memberType = "forum-members"
    /// JSON:API type of an instance-wide discussion type.
    private static let discussionTypeType = "forum-discussion-types"

    /// `forum-members` from a document's `included` member as `id → author`.
    /// The empty id is the placeholder for someone else's anonymous posting.
    static func authors(from included: [AnyJsonApiResource]) -> [String: ForumAuthor] {
        var authors: [String: ForumAuthor] = [:]
        for resource in included where resource.type == self.memberType && resource.id.isEmpty == false {
            let name = resource.rawAttributes["name"].flatMap(Self.string) ?? ""
            let avatar = resource.rawAttributes["avatar_url"].flatMap(Self.string)
            authors[resource.id] = ForumAuthor(id: resource.id, name: name, avatarUrl: avatar)
        }
        return authors
    }

    /// `forum-posting-reactions` from `included`, grouped `postingId → [reaction]`.
    /// The reaction's `posting` relationship links it back to its posting.
    static func reactions(from included: [AnyJsonApiResource], orgId: String) -> [String: [ForumReaction]] {
        var byPosting: [String: [ForumReaction]] = [:]
        for resource in included where resource.type == ForumPostingReactionResource.type {
            guard let postingId = Self.relatedId(resource.rawRelationships?["posting"]) else { continue }
            let emoji = resource.rawAttributes["emoji"].flatMap(Self.string) ?? ""
            let userId = Self.relatedId(resource.rawRelationships?["user"])
            let reaction = ForumReaction(
                id: resource.id,
                orgId: orgId,
                postingId: postingId,
                emoji: emoji,
                userId: userId
            )
            byPosting[postingId, default: []].append(reaction)
        }
        return byPosting
    }

    /// `forum-discussion-types` from `included` as `id → type`.
    static func discussionTypes(from included: [AnyJsonApiResource]) -> [String: ForumDiscussionType] {
        var types: [String: ForumDiscussionType] = [:]
        for resource in included where resource.type == self.discussionTypeType {
            let name = resource.rawAttributes["name"].flatMap(Self.string) ?? ""
            let icon = resource.rawAttributes["icon"].flatMap(Self.string)
            types[resource.id] = ForumDiscussionType(id: resource.id, name: name, icon: icon)
        }
        return types
    }

    /// Extracts a string from an `AnyJsonApiValue`, if it is one.
    private static func string(_ value: AnyJsonApiValue) -> String? {
        if case let .string(string) = value { return string }
        return nil
    }

    /// Reads `<rel>.data.id` from a relationship value (`included` resources
    /// carry their relationships as a nested `AnyJsonApiValue` object).
    private static func relatedId(_ relationship: AnyJsonApiValue?) -> String? {
        guard
            case let .object(relationship)? = relationship,
            case let .object(data)? = relationship["data"],
            case let .string(id)? = data["id"]
        else { return nil }
        return id
    }
}

// MARK: - Marks

private extension ForumSyncService {
    /// Discussion ids by what the person has to do with them; `nil` where
    /// the server did not tell. The list can do without, so a failure is
    /// neither thrown nor reported.
    struct Marks {
        var mine: Set<String>?
        var subscribed: Set<String>?

        static func fetch(
            courseId: String,
            discussions: [ForumDiscussionResource],
            client: JsonApiClient
        ) async -> Marks {
            async let mine = Self.mine(courseId: courseId, client: client)
            async let subscriptions = Self.subscriptions(courseId: courseId, client: client)
            let active = await subscriptions
            return await Marks(
                mine: mine,
                // A subscription to the discussion itself outweighs the one
                // to its topic.
                subscribed: active.map { active in
                    Set(discussions.filter { discussion in
                        active[discussion.id] ?? discussion.topicId.flatMap { active[$0] } ?? false
                    }.map(\.id))
                }
            )
        }

        private static func mine(courseId: String, client: JsonApiClient) async -> Set<String>? {
            let resources = try? await ServerProblemHold.silently {
                let userId = try await client.currentUserId()
                return try await client.fetchAllPages(
                    ForumDiscussionResource.self,
                    at: "courses/\(courseId)/forum-discussions",
                    filters: ["user-ids": userId]
                ).resources
            }
            return resources.map { Set($0.map(\.id)) }
        }

        /// Discussion or topic id → whether its notifications are on.
        private static func subscriptions(courseId: String, client: JsonApiClient) async -> [String: Bool]? {
            let resources = try? await ServerProblemHold.silently {
                try await client.fetchAllPages(
                    ForumSubscriptionResource.self,
                    at: "courses/\(courseId)/forum-subscriptions",
                    includes: ["subject"]
                ).resources
            }
            return resources?.reduce(into: [:]) { active, subscription in
                if let subject = subscription.subjectId { active[subject] = subscription.isActive }
            }
        }
    }
}

// MARK: - Session

public extension ForumSyncService {
    /// Cancels every request in flight and waits for it. A logout step
    /// between the epoch advance and the tenant wipe, so no discussion or
    /// posting of the previous account is written after the wipe.
    func reset() async {
        let stops = Array(self.running.values)
        self.running.removeAll()
        for stop in stops {
            await stop()
        }
    }

    /// Runs `work` as a task of its own that ``reset()`` can stop.
    /// - Parameter cancelsWithCaller: `false` for writes: leaving the page
    ///     must not tear down a posting that is already on its way.
    private func tracked<T: Sendable>(
        cancelsWithCaller: Bool = true,
        _ work: @Sendable @escaping () async throws -> T
    ) async throws -> T {
        let task = Task { try await work() }
        let id = UUID()
        self.running[id] = {
            task.cancel()
            _ = await task.result
        }
        defer { self.running[id] = nil }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            if cancelsWithCaller { task.cancel() }
        }
    }
}

// MARK: - Availability

public extension JsonApiError {
    /// Whether the API does not offer this forum: access denied, or a route
    /// or discussion that does not exist. The web interface may still.
    var isForumUnavailable: Bool {
        self.status == 403 || self.status == 404
    }
}
