//
// BlubberTimeline.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Composes what a channel view renders: stored comments in timeline
// order, a gap row wherever the known history has a hole, the unread
// divider before the first unseen message by someone else, and the
// outbox items at the end.
//

import Foundation

/// One row of a channel timeline.
public enum BlubberTimelineRow: Hashable, Sendable, Identifiable {
    /// History between two known windows is missing; `range` names it.
    case gap(BlubberRange)
    /// "N new messages" marker.
    case unreadDivider(count: Int)
    /// A stored comment.
    case comment(BlubberComment)
    /// A message of the user that the server has not confirmed yet.
    case outbox(BlubberOutboxItem)

    public var id: String {
        switch self {
        case let .gap(range): "gap-\(range.from.timeIntervalSince1970)"
        case .unreadDivider: "unread"
        case let .comment(comment): "c-\(comment.id)"
        case let .outbox(item): "o-\(item.id)"
        }
    }
}

/// Builds the rows of a channel view.
public enum BlubberTimeline {
    /// Rows for `comments` (any order), the known `ranges`, the pending
    /// `outbox` and the local read marker. `currentUserId` excludes own
    /// messages from the unread count.
    public static func rows(
        comments: [BlubberComment],
        ranges: BlubberRangeSet,
        outbox: [BlubberOutboxItem],
        visitedAt: Date?,
        currentUserId: String
    ) -> [BlubberTimelineRow] {
        let sorted = comments.sortedByTimeline()
        let unreadCount = BlubberChannelSyncEngine.unreadCount(
            in: sorted, visitedAt: visitedAt, currentUserId: currentUserId
        )
        var gaps = ranges.gaps()
        var rows: [BlubberTimelineRow] = []
        var dividerPlaced = unreadCount == 0
        for comment in sorted {
            while let gap = gaps.first, comment.mkdate >= gap.to {
                rows.append(.gap(gap))
                gaps.removeFirst()
            }
            if dividerPlaced == false, Self.isUnread(comment, visitedAt: visitedAt, currentUserId: currentUserId) {
                rows.append(.unreadDivider(count: unreadCount))
                dividerPlaced = true
            }
            rows.append(.comment(comment))
        }
        rows.append(contentsOf: gaps.map { .gap($0) })
        let pending = outbox.filter(Self.isPending).sorted { $0.createdAt < $1.createdAt }
        rows.append(contentsOf: pending.map { .outbox($0) })
        return rows
    }

    private static func isUnread(_ comment: BlubberComment, visitedAt: Date?, currentUserId: String) -> Bool {
        guard comment.authorId != currentUserId else { return false }
        guard let visitedAt else { return true }
        return comment.mkdate > visitedAt
    }

    private static func isPending(_ item: BlubberOutboxItem) -> Bool {
        if case .sent = item.state { return false }
        return true
    }
}
