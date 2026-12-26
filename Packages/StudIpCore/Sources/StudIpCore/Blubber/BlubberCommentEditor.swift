//
// BlubberCommentEditor.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Edits and deletes the user's own comments: the local row changes
// first, the server call follows, and a failure puts the row back.
//

import Foundation

/// Optimistic edit and delete of own comments.
public actor BlubberCommentEditor {
    /// Why a change did not stick; the local row is already restored.
    public struct Failure: Error, Equatable, Sendable {
        /// HTTP status, `nil` for transport failures.
        public let status: Int?
    }

    private let clientProvider: @Sendable (String) async throws -> JsonApiClient
    private let commentRepository: any BlubberCommentRepository
    private let now: @Sendable () -> Date
    /// Session generation; a change started before a logout restores nothing.
    private let sessionEpoch: SessionEpoch

    /// Creates the editor.
    public init(
        clientProvider: @Sendable @escaping (String) async throws -> JsonApiClient,
        commentRepository: any BlubberCommentRepository,
        now: @Sendable @escaping () -> Date = { Date() },
        sessionEpoch: SessionEpoch = .shared
    ) {
        self.clientProvider = clientProvider
        self.commentRepository = commentRepository
        self.now = now
        self.sessionEpoch = sessionEpoch
    }

    /// Replaces the text of `comment`; on failure the previous text returns.
    public func edit(_ comment: BlubberComment, content: String) async throws {
        let epoch = self.sessionEpoch.current
        let edited = Self.applying(content, to: comment, at: self.now())
        try await self.commentRepository.upsertAll([edited])
        do {
            let client = try await self.clientProvider(comment.orgId)
            try await client.patchWithoutResponse(
                id: comment.id,
                type: BlubberCommentResource.type,
                fields: ["content": .string(content)],
                at: "blubber-comments/\(comment.id)"
            )
        } catch {
            await self.restore(comment, epoch: epoch)
            throw Self.failure(error)
        }
    }

    /// Removes `comment`; on failure it reappears. One the server no longer
    /// has counts as removed.
    public func delete(_ comment: BlubberComment) async throws {
        let epoch = self.sessionEpoch.current
        try await self.commentRepository.delete(ids: [comment.id], orgId: comment.orgId)
        do {
            let client = try await self.clientProvider(comment.orgId)
            try await client.delete(at: "blubber-comments/\(comment.id)")
        } catch let error as JsonApiError where error.status == 404 || error.status == 410 {
            return
        } catch {
            await self.restore(comment, epoch: epoch)
            throw Self.failure(error)
        }
    }

    /// Puts the previous row back, unless the user signed out while the
    /// request ran: a write after the wipe would outlive it.
    private func restore(_ comment: BlubberComment, epoch: SessionEpoch.Token) async {
        guard self.sessionEpoch.isCurrent(epoch) else { return }
        try? await self.commentRepository.upsertAll([comment])
    }

    /// The comment with new text; the body is shown as plain text until the
    /// next window refresh brings the server's rendering.
    static func applying(_ content: String, to comment: BlubberComment, at date: Date) -> BlubberComment {
        let escaped = content
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        return BlubberComment(
            id: comment.id,
            orgId: comment.orgId,
            threadId: comment.threadId,
            authorId: comment.authorId,
            authorName: comment.authorName,
            bodyHtml: escaped,
            bodyPlain: content,
            contentRaw: content,
            isWritable: comment.isWritable,
            mkdate: comment.mkdate,
            chdate: date,
            authorAvatarURL: comment.authorAvatarURL
        )
    }

    private static func failure(_ error: Error) -> Failure {
        Failure(status: (error as? JsonApiError)?.status)
    }
}
