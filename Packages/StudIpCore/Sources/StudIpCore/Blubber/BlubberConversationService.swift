//
// BlubberConversationService.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Starting a private chat, managing its participants and following a
// channel. A private chat is three server calls – create, invite, first
// message – and the JSON:API has no DELETE for threads, so a half-done
// attempt must never start over: the draft remembers what already
// happened and a retry continues where it stopped. Every step is stored
// before the next request goes out, so this also holds after the form was
// closed or the app was quit.
//

import Foundation

/// A private chat in the making; carried between attempts and stored until the
/// chat is finished or the draft discarded.
public struct BlubberPrivateChatDraft: Sendable, Equatable, Codable {
    /// Set once the thread exists on the server.
    public var threadId: String?
    /// Set once the invitations went through.
    public var invited: Bool
    /// People an invitation went out to whose answer did not come; `nil`
    /// while Stud.IP certainly invited nobody. They may be in the chat and
    /// read its first message, and the API cannot take them out again.
    public var possiblyInvitedIds: Set<String>?
    /// Chats known before the first attempt to create this one; `nil` while
    /// the server certainly has no chat of this draft. A later attempt first
    /// looks for a chat the server created although its answer was lost, by
    /// its text, so the message must not change any more once this is set.
    public var knownThreadIds: Set<String>?
    /// Set before the first message is sent for the first time; a later
    /// attempt first looks for it in the chat.
    public var messageAttempted = false
    /// Set once the first message went out: the comment the server created.
    public var postedMessage: BlubberComment?
    /// Who takes part besides the author.
    public var participants: [UserSummary]
    /// The first message; a chat without one is never created.
    public var message: String

    /// Creates a draft.
    public init(
        threadId: String? = nil,
        invited: Bool = false,
        postedMessage: BlubberComment? = nil,
        participants: [UserSummary],
        message: String
    ) {
        self.threadId = threadId
        self.invited = invited
        self.postedMessage = postedMessage
        self.participants = participants
        self.message = message
    }
}

/// Creates private chats, edits their participants and follows channels.
public actor BlubberConversationService {
    /// How far an attempt got.
    public enum StartResult: Sendable, Equatable {
        /// The chat exists and carries its first message.
        case created(BlubberThread)
        /// A step failed; `draft` resumes at exactly that step.
        case incomplete(draft: BlubberPrivateChatDraft, status: Int?)
    }

    private let clientProvider: @Sendable (String) async throws -> JsonApiClient
    private let threadRepository: any BlubberThreadRepository
    private let commentRepository: any BlubberCommentRepository
    private let draftStore: any BlubberDraftStore
    /// Session generation; a call started before a logout stores nothing.
    private let sessionEpoch: SessionEpoch
    /// The latest attempt of each organisation. A closed form does not end
    /// its attempt, so the next one has to wait for it.
    private var attempts: [String: Task<StartResult, Never>] = [:]
    /// How often each organisation's chat was discarded; an attempt started
    /// before the last time stores nothing more.
    private var discards: [String: Int] = [:]

    /// Creates the service.
    public init(
        clientProvider: @Sendable @escaping (String) async throws -> JsonApiClient,
        threadRepository: any BlubberThreadRepository,
        commentRepository: any BlubberCommentRepository,
        draftStore: any BlubberDraftStore,
        sessionEpoch: SessionEpoch = .shared
    ) {
        self.clientProvider = clientProvider
        self.threadRepository = threadRepository
        self.commentRepository = commentRepository
        self.draftStore = draftStore
        self.sessionEpoch = sessionEpoch
    }

    // MARK: - Private chat

    /// The private chat that was not finished, to continue from. Waits for an
    /// attempt that is still running.
    public func unfinishedChat(orgId: String) async -> BlubberPrivateChatDraft? {
        _ = await self.attempts[orgId]?.value
        return self.draftStore.load(forOrgId: orgId)
    }

    /// Gives up on the unfinished chat; an attempt that is still running
    /// stops before its next step.
    public func discardUnfinishedChat(orgId: String) {
        self.discards[orgId, default: 0] += 1
        try? self.draftStore.save(nil, forOrgId: orgId)
    }

    /// Runs the three steps of ``BlubberPrivateChatDraft``, resuming the
    /// unfinished ones. The thread is stored locally only once it carries
    /// its first message.
    public func startPrivateChat(_ draft: BlubberPrivateChatDraft, orgId: String) async -> StartResult {
        let epoch = self.sessionEpoch.current
        let discards = self.discards[orgId, default: 0]
        let earlier = self.attempts[orgId]
        let attempt = Task {
            _ = await earlier?.value
            return await self.runAttempt(draft, orgId: orgId, epoch: epoch, discards: discards)
        }
        self.attempts[orgId] = attempt
        return await attempt.value
    }

    private func runAttempt(
        _ draft: BlubberPrivateChatDraft,
        orgId: String,
        epoch: SessionEpoch.Token,
        discards: Int
    ) async -> StartResult {
        var draft = draft
        guard let client = try? await self.clientProvider(orgId) else { return .incomplete(draft: draft, status: nil) }
        let session = Session(orgId: orgId, client: client, epoch: epoch, discards: discards)
        do {
            let threadId = try await self.createOrFindThread(for: &draft, in: session)
            draft.threadId = threadId
            try self.keep(draft, in: session)
            if draft.invited == false {
                try await self.inviteParticipants(of: &draft, to: threadId, in: session)
            }
            let comment = try await self.postOrFindFirstMessage(of: &draft, threadId: threadId, in: session)
            draft.postedMessage = comment
            try self.keep(draft, in: session)
            let thread = try await self.storeThread(threadId, in: session)
            try self.check(session)
            try await self.commentRepository.upsertAll([comment])
            try? self.draftStore.save(nil, forOrgId: orgId)
            return .created(thread)
        } catch {
            if await self.isThreadGone(of: draft, after: error, client: client) {
                draft = BlubberPrivateChatDraft(participants: draft.participants, message: draft.message)
                try? self.keep(draft, in: session)
            }
            return .incomplete(draft: draft, status: (error as? JsonApiError)?.status)
        }
    }

    /// Whether the chat of `draft` no longer exists for the person: every
    /// further attempt would fail there, so the next one has to start anew.
    private func isThreadGone(
        of draft: BlubberPrivateChatDraft,
        after error: any Error,
        client: JsonApiClient
    ) async -> Bool {
        guard let threadId = draft.threadId, Self.isAbsence(error) else { return false }
        do {
            _ = try await client.fetch(BlubberThreadResource.self, at: "blubber-threads/\(threadId)")
            return false
        } catch {
            return Self.isAbsence(error)
        }
    }

    private static func isAbsence(_ error: any Error) -> Bool {
        let status = (error as? JsonApiError)?.status
        return status == 403 || status == 404
    }

    /// What every step of one attempt works with.
    private struct Session {
        let orgId: String
        let client: JsonApiClient
        let epoch: SessionEpoch.Token
        let discards: Int
    }

    /// Throws once the person signed out or discarded the chat.
    private func check(_ session: Session) throws {
        try self.sessionEpoch.check(session.epoch)
        guard self.discards[session.orgId, default: 0] == session.discards else { throw CancellationError() }
    }

    /// Stores a step before the next request, which the app may not outlive.
    private func keep(_ draft: BlubberPrivateChatDraft, in session: Session) throws {
        try self.check(session)
        try self.draftStore.save(draft, forOrgId: session.orgId)
    }

    /// Notes in `draft` what the next request may do on the server. When the
    /// note cannot be stored, the request does not go out and `draft` stays as
    /// it was.
    private func note(
        in draft: inout BlubberPrivateChatDraft,
        session: Session,
        _ change: (inout BlubberPrivateChatDraft) -> Void
    ) throws {
        var noted = draft
        change(&noted)
        try self.keep(noted, in: session)
        draft = noted
    }

    private func createOrFindThread(
        for draft: inout BlubberPrivateChatDraft,
        in session: Session
    ) async throws -> String {
        if let threadId = draft.threadId { return threadId }
        if let known = draft.knownThreadIds {
            let created = try await self.createdThread(
                message: draft.message,
                notIn: known,
                orgId: session.orgId,
                client: session.client
            )
            if let created { return created }
            return try await self.createThread(client: session.client, message: draft.message)
        }
        let stored = await (try? self.threadRepository.all(forOrgId: session.orgId)) ?? []
        try self.note(in: &draft, session: session) { $0.knownThreadIds = Set(stored.map(\.id)) }
        do {
            return try await self.createThread(client: session.client, message: draft.message)
        } catch let error as JsonApiError where error.provesNothingHappened {
            draft.knownThreadIds = nil
            try self.keep(draft, in: session)
            throw error
        }
    }

    /// The chat an earlier attempt created although its answer was lost. Only
    /// one that nobody can have used qualifies: written by the user, with this
    /// very message, without comments and without anybody else in it. The
    /// comments are asked for, because Stud.IP reports the current time as the
    /// latest activity of a chat that has none.
    private func createdThread(
        message: String,
        notIn known: Set<String>,
        orgId: String,
        client: JsonApiClient
    ) async throws -> String? {
        let userId = try await client.currentUserId()
        let page = try await client.fetchAllPages(
            BlubberThreadResource.self,
            at: "blubber-threads",
            pageSize: BlubberSyncService.listPageSize,
            fields: ["blubber-threads": BlubberThreadResource.sparseFields + ["content"]]
        )
        let candidates = page.resources.filter { resource in
            known.contains(resource.id) == false
                && resource.authorId == userId
                && resource.contextType == BlubberContextType.private.rawValue
                && BlubberOutboxPolicy.isSameText(
                    message,
                    raw: resource.content ?? "",
                    plain: HtmlBodySanitizer.plainText(BlubberMarkup.body(fromContentHtml: resource.contentHtml) ?? "")
                )
        }
        for candidate in candidates {
            let people = try await self.participants(threadId: candidate.id, orgId: orgId)
            guard people.map(\.id) == [userId] else { continue }
            let comments = try await client.blubberComments(threadId: candidate.id, orgId: orgId)
            if comments.isEmpty { return candidate.id }
        }
        return nil
    }

    private func createThread(client: JsonApiClient, message: String) async throws -> String {
        let body = JsonApiWriteBody(
            type: BlubberThreadResource.type,
            attributes: ["context-type": .string(BlubberContextType.private.rawValue), "content": .string(message)]
        )
        let document = try await client.post(BlubberThreadResource.self, body: body, at: "blubber-threads")
        guard case let .single(resource) = document.data else {
            throw JsonApiError(status: -1, code: "decode", title: "Unexpected collection", detail: nil)
        }
        return resource.id
    }

    /// Notes whom the invitation is for before it goes out: when its answer
    /// gets lost, nobody of them may silently disappear from the draft.
    private func inviteParticipants(
        of draft: inout BlubberPrivateChatDraft,
        to threadId: String,
        in session: Session
    ) async throws {
        let userIds = draft.participants.map(\.id)
        let earlier = draft.possiblyInvitedIds
        try self.note(in: &draft, session: session) { $0.possiblyInvitedIds = (earlier ?? []).union(userIds) }
        do {
            try await self.invite(userIds, to: threadId, client: session.client)
        } catch let error as JsonApiError where error.provesNothingHappened {
            draft.possiblyInvitedIds = earlier
            try self.keep(draft, in: session)
            throw error
        }
        draft.invited = true
        try self.keep(draft, in: session)
    }

    private func invite(_ userIds: [String], to threadId: String, client: JsonApiClient) async throws {
        guard userIds.isEmpty == false else { return }
        try await client.writeRelationship(
            method: "POST",
            type: "users",
            ids: userIds,
            at: "blubber-threads/\(threadId)/relationships/mentions"
        )
    }

    private func postOrFindFirstMessage(
        of draft: inout BlubberPrivateChatDraft,
        threadId: String,
        in session: Session
    ) async throws -> BlubberComment {
        if let posted = draft.postedMessage { return posted }
        if draft.messageAttempted {
            let message = draft.message
            let userId = try await session.client.currentUserId()
            let sent = try await session.client.blubberComments(threadId: threadId, orgId: session.orgId).first {
                $0.authorId == userId
                    && BlubberOutboxPolicy.isSameText(message, raw: $0.contentRaw, plain: $0.bodyPlain)
            }
            if let sent { return sent }
        }
        try self.note(in: &draft, session: session) { $0.messageAttempted = true }
        return try await self.postFirstMessage(
            draft.message, threadId: threadId, orgId: session.orgId, client: session.client
        )
    }

    private func postFirstMessage(
        _ message: String,
        threadId: String,
        orgId: String,
        client: JsonApiClient
    ) async throws -> BlubberComment {
        let body = JsonApiWriteBody(type: BlubberCommentResource.type, attributes: ["content": .string(message)])
        let document = try await client.post(
            BlubberCommentResource.self,
            body: body,
            at: "blubber-threads/\(threadId)/comments"
        )
        guard case let .single(resource) = document.data else {
            throw JsonApiError(status: -1, code: "decode", title: "Unexpected collection", detail: nil)
        }
        return BlubberComment.from(resource, orgId: orgId, threadId: threadId, authorNames: [:])
    }

    // MARK: - Participants

    /// Everyone taking part, resolved to names via `include=mentions`.
    public func participants(threadId: String, orgId: String) async throws -> [UserSummary] {
        let client = try await self.clientProvider(orgId)
        let document = try await client.fetch(
            BlubberThreadResource.self,
            at: "blubber-threads/\(threadId)",
            includes: ["mentions"],
            fields: ["users": ["formatted-name", "username"]]
        )
        return document.included
            .filter { $0.type == "users" }
            .map { resource in
                var name = ""
                var username = ""
                if case let .string(value)? = resource.rawAttributes["formatted-name"] { name = value }
                if case let .string(value)? = resource.rawAttributes["username"] { username = value }
                return UserSummary(id: resource.id, orgId: orgId, username: username, formattedName: name)
            }
            .sorted { $0.formattedName.localizedCaseInsensitiveCompare($1.formattedName) == .orderedAscending }
    }

    /// Invites more people into an existing private chat.
    public func addParticipants(_ userIds: [String], threadId: String, orgId: String) async throws {
        let client = try await self.clientProvider(orgId)
        try await self.invite(userIds, to: threadId, client: client)
    }

    /// Leaves a private chat. The API only lets someone remove themselves,
    /// so this is "leave", never "remove that person".
    public func leave(threadId: String, orgId: String, userId: String) async throws {
        let client = try await self.clientProvider(orgId)
        try await client.writeRelationship(
            method: "DELETE",
            type: "users",
            ids: [userId],
            at: "blubber-threads/\(threadId)/relationships/mentions"
        )
        try await self.commentRepository.deleteAll(threadId: threadId, orgId: orgId)
        try await self.threadRepository.delete(id: threadId, orgId: orgId)
    }

    // MARK: - Follow

    /// Turns notifications for a channel on or off and stores the result.
    @discardableResult
    public func setFollowed(_ followed: Bool, threadId: String, orgId: String) async throws -> BlubberThread {
        let epoch = self.sessionEpoch.current
        let client = try await self.clientProvider(orgId)
        let document = try await client.patch(
            BlubberThreadResource.self,
            id: threadId,
            type: BlubberThreadResource.type,
            fields: ["is-followed": .boolean(followed)],
            at: "blubber-threads/\(threadId)"
        )
        guard case let .single(resource) = document.data else {
            throw JsonApiError(status: -1, code: "decode", title: "Unexpected collection", detail: nil)
        }
        let stored = try? await self.threadRepository.find(id: threadId, orgId: orgId)
        let thread = BlubberThread.from(resource, orgId: orgId, localVisitedAt: stored?.localVisitedAt)
        try self.sessionEpoch.check(epoch)
        try await self.threadRepository.upsertAll([thread])
        return thread
    }

    private func storeThread(_ threadId: String, in session: Session) async throws -> BlubberThread {
        let document = try await session.client.fetch(
            BlubberThreadResource.self,
            at: "blubber-threads/\(threadId)",
            fields: ["blubber-threads": BlubberThreadResource.sparseFields]
        )
        guard case let .single(resource) = document.data else {
            throw JsonApiError(status: -1, code: "decode", title: "Unexpected collection", detail: nil)
        }
        let thread = BlubberThread.from(resource, orgId: session.orgId, localVisitedAt: nil)
        // Signed out while the requests ran: the chat belongs to the previous
        // account and must not outlive the wipe.
        try self.check(session)
        try await self.threadRepository.upsertAll([thread])
        return thread
    }
}
