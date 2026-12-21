//
//  ForumReplyAttempt.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  One attempt to send a forum reply, kept until its outcome is known.
//
//  The server has no idempotency key for a posting. When the answer to a
//  reply gets lost, the posting may exist nevertheless; sending it again
//  would post it twice. The attempt remembers what was sent and which
//  postings existed before, so a fresh fetch can tell whether it arrived.
//

import Foundation

/// A reply on its way, comparable with the postings the server returns.
public struct ForumReplyAttempt: Sendable, Equatable {
    /// The reply body as HTML, as it was sent.
    public let content: String
    /// The quoted posting, if any.
    public let parentId: String?
    /// Postings of the discussion known before the attempt.
    public let knownPostingIds: Set<String>

    /// Creates an attempt.
    public init(content: String, parentId: String?, knownPostingIds: Set<String>) {
        self.content = content
        self.parentId = parentId
        self.knownPostingIds = knownPostingIds
    }

    /// The posting this attempt created, or `nil` when it is not among
    /// `postings`: a new one of the current user with the same text.
    public func arrived(in postings: [ForumPosting], currentUserId: String) -> ForumPosting? {
        let sent = Self.comparable(HtmlBodySanitizer.plainText(self.content))
        return postings.first { posting in
            self.knownPostingIds.contains(posting.id) == false
                && posting.author?.id == currentUserId
                && Self.comparable(posting.bodyPlain) == sent
        }
    }

    /// Letters and digits only. The server turns links, smileys and
    /// typography into markup, so punctuation and spacing may come back
    /// changed. A text without any letter or digit is compared as it is.
    private static func comparable(_ text: String) -> String {
        let core = String(String.UnicodeScalarView(text.unicodeScalars.filter(CharacterSet.alphanumerics.contains)))
        return core.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : core
    }
}
