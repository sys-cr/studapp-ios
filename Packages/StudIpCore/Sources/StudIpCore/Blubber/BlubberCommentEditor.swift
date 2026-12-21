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

    /// Creates the editor.
    public init(
        clientProvider: @Sendable @escaping (String) async throws -> JsonApiClient,
        commentRepository: any BlubberCommentRepository,
        now: @Sendable @escaping () -> Date = { Date() }
    ) {
        self.clientProvider = clientProvider
        self.commentRepository = commentRepository
        self.now = now
    }

    /// Replaces the text of `comment`; on failure the previous text returns.
    public func edit(_ comment: BlubberComment, content: String) async throws {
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
            try? await self.commentRepository.upsertAll([comment])
            throw Self.failure(error)
        }
    }

    /// Removes `comment`; on failure it reappears.
    public func delete(_ comment: BlubberComment) async throws {
        try await self.commentRepository.delete(ids: [comment.id], orgId: comment.orgId)
        do {
            let client = try await self.clientProvider(comment.orgId)
            try await client.delete(at: "blubber-comments/\(comment.id)")
        } catch {
            try? await self.commentRepository.upsertAll([comment])
            throw Self.failure(error)
        }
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
