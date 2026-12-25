//
// BlubberOutbox.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// A message the user sent lives in the outbox until the server confirms
// it. The policy is pure: strictly serial per channel, exponential
// backoff, final rejections stay on the message, and – because the
// JSON:API has no idempotency key – a duplicate check against the channel
// before every retry.
//

import Foundation

/// A queued outgoing comment.
public struct BlubberOutboxItem: Hashable, Sendable, Codable, Identifiable {
    /// Delivery state of a queued comment.
    public enum State: Hashable, Sendable, Codable {
        /// Waiting; eligible once `nextAttemptAt` has passed.
        case pending(nextAttemptAt: Date)
        /// A request is in flight.
        case sending
        /// The server rejected it for good; the user decides.
        case failed(status: Int)
        /// Delivered; the local row was re-keyed to `serverId`.
        case sent(serverId: String)
    }

    /// Local UUID; replaced by the server ID after delivery.
    public let id: String
    /// Slug of the institution.
    public let orgId: String
    /// Target channel.
    public let threadId: String
    /// The sending user.
    public let authorId: String
    /// Raw text as typed.
    public let content: String
    /// When the user hit send, by the device clock.
    public let createdAt: Date
    /// Delivery attempts so far.
    public var attempt: Int
    /// Current delivery state.
    public var state: State
    /// Ids of comments with the same author and text that are not this
    /// message: they were in the channel when it was queued, or another
    /// queued message became them.
    public var foreignCommentIds: Set<String>

    /// Creates an outbox item.
    public init(
        id: String,
        orgId: String,
        threadId: String,
        authorId: String,
        content: String,
        createdAt: Date,
        attempt: Int = 0,
        state: State,
        foreignCommentIds: Set<String> = []
    ) {
        self.id = id
        self.orgId = orgId
        self.threadId = threadId
        self.authorId = authorId
        self.content = content
        self.createdAt = createdAt
        self.attempt = attempt
        self.state = state
        self.foreignCommentIds = foreignCommentIds
    }
}

/// Scheduling and failure rules for the outbox.
public enum BlubberOutboxPolicy {
    /// Delay before the first retry.
    public static let baseDelay: TimeInterval = 2
    /// Upper bound of the backoff.
    public static let maxDelay: TimeInterval = 300
    /// How far a server `mkdate` may precede the send time and still count as
    /// the same message; covers what the measured clock offset leaves over.
    public static let clockSkew: TimeInterval = 60

    /// Exponential backoff without jitter: 2 s, 4 s, 8 s … capped.
    public static func delay(forAttempt attempt: Int) -> TimeInterval {
        min(self.maxDelay, self.baseDelay * pow(2, Double(max(0, attempt - 1))))
    }

    /// Backoff spread by ±20 %; `jitter` is a uniform random value in `0...1`.
    public static func delay(forAttempt attempt: Int, jitter: Double) -> TimeInterval {
        let clamped = min(max(jitter, 0), 1)
        return self.delay(forAttempt: attempt) * (0.8 + 0.4 * clamped)
    }

    /// Whether a failure is worth another attempt. `nil` or a non-positive
    /// status means no HTTP answer at all (offline, timeout).
    public static func isRetryable(status: Int?) -> Bool {
        guard let status, status > 0 else { return true }
        return status == 401 || status == 408 || status == 429 || status >= 500
    }

    /// The item after a failed attempt: rescheduled or parked as failed.
    public static func afterFailure(
        _ item: BlubberOutboxItem,
        status: Int?,
        now: Date,
        jitter: Double
    ) -> BlubberOutboxItem {
        var next = item
        if self.isRetryable(status: status) {
            next.attempt += 1
            let wait = self.delay(forAttempt: next.attempt, jitter: jitter)
            next.state = .pending(nextAttemptAt: now.addingTimeInterval(wait))
        } else {
            next.state = .failed(status: status ?? 0)
        }
        return next
    }

    /// Items left in `.sending` by an interrupted delivery – app killed,
    /// jetsam, task cancelled – made due again. A drain only starts when no
    /// other drain of the org runs, so any `.sending` item it finds is stale;
    /// without this a single one would block its channel for good. The
    /// attempt counter goes up so the next delivery first checks the channel
    /// for the copy the server may already hold.
    public static func recoverInterrupted(_ items: [BlubberOutboxItem], now: Date) -> [BlubberOutboxItem] {
        items.filter { $0.state == .sending }.map { item in
            var next = item
            next.attempt += 1
            next.state = .pending(nextAttemptAt: now)
            return next
        }
    }

    /// The oldest due item whose channel has nothing in flight.
    public static func nextToSend(_ items: [BlubberOutboxItem], now: Date) -> BlubberOutboxItem? {
        let busyThreads = Set(items.filter { $0.state == .sending }.map(\.threadId))
        return items
            .filter { item in
                guard case let .pending(nextAttemptAt) = item.state else { return false }
                return nextAttemptAt <= now && busyThreads.contains(item.threadId) == false
            }
            .min { $0.createdAt < $1.createdAt }
    }

    /// The earliest server time the copy of `item` can carry. `clockOffset`
    /// is how far the server clock is ahead of the device clock. A device
    /// clock that was set back since the message was queued counts as well.
    public static func earliestCopy(of item: BlubberOutboxItem, now: Date, clockOffset: TimeInterval) -> Date {
        min(item.createdAt, now).addingTimeInterval(clockOffset - self.clockSkew)
    }

    /// A comment the server already holds for this item, if any: same
    /// author, same text, created no earlier than `notBefore` (server time).
    ///
    /// `foreignCommentIds` of the item are left out; otherwise a second,
    /// identical message would match the first one.
    public static func duplicate(
        of item: BlubberOutboxItem,
        in comments: [BlubberComment],
        notBefore: Date
    ) -> BlubberComment? {
        comments.first {
            $0.mkdate >= notBefore
                && item.foreignCommentIds.contains($0.id) == false
                && self.matches(item, $0)
        }
    }

    /// Whether `comment` says the same as `item`, whenever it was written.
    static func matches(_ item: BlubberOutboxItem, _ comment: BlubberComment) -> Bool {
        comment.authorId == item.authorId
            && self.isSameText(item.content, raw: comment.contentRaw, plain: comment.bodyPlain)
    }

    /// Whether the server stored `text`, given as raw markup and plain text.
    static func isSameText(_ text: String, raw: String, plain: String) -> Bool {
        let needle = self.normalise(text)
        return self.normalise(raw) == needle || self.normalise(plain) == needle
    }

    private static func normalise(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
