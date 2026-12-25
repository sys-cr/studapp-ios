//
// JsonApiClient+BlubberComments.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Reads the comments of a channel to find a message whose answer was lost.
//

import Foundation

extension JsonApiClient {
    /// Every comment of a channel, or those created after `since`. Unsorted,
    /// as some servers refuse the sort field.
    func blubberComments(threadId: String, orgId: String, since: Date? = nil) async throws -> [BlubberComment] {
        let page = try await self.fetchAllPages(
            BlubberCommentResource.self,
            at: "blubber-threads/\(threadId)/comments",
            filters: since.map { ["since": Self.iso8601NoFractional.string(from: $0)] } ?? [:],
            includes: ["author"],
            pageSize: BlubberChannelSyncEngine.windowLimit,
            fields: [
                "blubber-comments": BlubberCommentResource.sparseFields,
                "users": BlubberCommentResource.authorFields
            ]
        )
        let names = BlubberComment.authorNames(from: page.included)
        let avatars = BlubberComment.authorAvatars(from: page.included)
        return page.resources.map {
            BlubberComment.from($0, orgId: orgId, threadId: threadId, authorNames: names, authorAvatars: avatars)
        }
    }
}
