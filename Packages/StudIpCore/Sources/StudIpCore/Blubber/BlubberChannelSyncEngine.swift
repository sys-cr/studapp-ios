//
// BlubberChannelSyncEngine.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// IO-free state machine for one channel's history: local state and a
// server response in, the next request and persistence effects out. No
// Core Data, no URLSession, no SwiftUI – the same rules are meant to be
// ported to Kotlin unchanged.
//
// Paging (Stud.IP 6.2): the newest window comes from `sort=-mkdate`, new
// messages from `filter[since]` (strict), older history from
// `filter[before]` (strict). Edits and deletions are invisible to a
// forward delta, so the newest window is re-fetched on open and on every
// fifth poll and diffed against what is known.
//
// Equal timestamps: Stud.IP stamps whole seconds, and a full page can end
// in the middle of a run of messages from the same second. With strict
// filters the rest of that run is never asked for again if the window
// claims the second as complete. A full page therefore leaves its edge
// second out of the complete window (see `completeWindow`), so the next
// request covers it again; retention never splits a second either.
//

import Foundation

/// Persisted sync state of one channel.
public struct BlubberChannelSyncState: Hashable, Sendable, Codable {
    /// Windows of history known to be complete.
    public var ranges = BlubberRangeSet()
    /// `true` once a backfill reached the beginning of the channel.
    public var historyExhausted = false
    /// Polls since the channel was opened; drives the window refresh.
    public var pollCount = 0
    /// Set when the server rejected `sort=-mkdate`: history is unavailable
    /// and only messages after this anchor are ever fetched.
    public var sinceInstallAnchor: Date?

    /// Creates the state of a never-synced channel.
    public init() {}
}

/// What the caller wants to happen.
public enum BlubberSyncTrigger: Hashable, Sendable {
    /// The channel view appears.
    case open
    /// A poll tick while the channel is open.
    case poll
    /// The user reached the oldest known message.
    case loadOlder
    /// The user asked for the history right before `before` (a gap row).
    case fillGap(before: Date)

    /// Whether the call is about older messages rather than the newest.
    var isHistory: Bool {
        switch self {
        case .open, .poll: false
        case .loadOlder, .fillGap: true
        }
    }
}

/// A request the caller has to perform against the JSON:API.
public enum BlubberSyncRequest: Hashable, Sendable {
    /// `sort=-mkdate&page[limit]=limit` – newest window, also the refresh.
    case tail(limit: Int)
    /// `filter[since]=since&page[limit]=limit` in ascending order.
    case delta(since: Date, limit: Int)
    /// `sort=-mkdate&filter[before]=before&page[limit]=limit`.
    case backfill(before: Date, limit: Int)
}

/// The server's answer to a ``BlubberSyncRequest``.
public struct BlubberSyncResponse: Sendable {
    /// Decoded comments in any order.
    public let comments: [BlubberComment]
    /// The `page[limit]` that was requested.
    public let requestedLimit: Int
    /// `true` when the server answered `400` to the sort parameter.
    public let sortRejected: Bool
    /// Wall-clock time the response arrived (server-anchored later).
    public let receivedAt: Date

    /// Creates a response.
    public init(comments: [BlubberComment], requestedLimit: Int, sortRejected: Bool = false, receivedAt: Date) {
        self.comments = comments
        self.requestedLimit = requestedLimit
        self.sortRejected = sortRejected
        self.receivedAt = receivedAt
    }
}

/// Persistence effect produced by applying a response.
public enum BlubberSyncEffect: Hashable, Sendable {
    /// Insert or replace these comments.
    case upsert([BlubberComment])
    /// Remove comments the server no longer has.
    case delete(Set<String>)
}

/// Planning and applying rules for one channel.
public enum BlubberChannelSyncEngine {
    /// Size of the newest window and of one backfill page.
    public static let windowLimit = 50
    /// Page size of a forward delta.
    public static let deltaLimit = 200
    /// Every n-th poll re-fetches the newest window instead of a delta.
    public static let refreshEvery = 5
    /// Seconds a delta reaches back behind the newest known `mkdate`.
    public static let overlap: TimeInterval = 1

    // MARK: - Planning

    /// Decides the next request for `trigger`; `nil` means nothing to do.
    public static func plan(
        _ trigger: BlubberSyncTrigger,
        state: inout BlubberChannelSyncState
    ) -> BlubberSyncRequest? {
        if let anchor = state.sinceInstallAnchor {
            return self.planSinceInstall(trigger, anchor: anchor, state: &state)
        }
        switch trigger {
        case .open:
            return .tail(limit: self.windowLimit)
        case .poll:
            state.pollCount += 1
            guard let newest = state.ranges.newest, state.pollCount % self.refreshEvery != 0 else {
                return .tail(limit: self.windowLimit)
            }
            return .delta(since: newest.addingTimeInterval(-self.overlap), limit: self.deltaLimit)
        case .loadOlder:
            guard state.historyExhausted == false, let oldest = state.ranges.oldest else { return nil }
            return .backfill(before: oldest, limit: self.windowLimit)
        case let .fillGap(before):
            return .backfill(before: before, limit: self.windowLimit)
        }
    }

    private static func planSinceInstall(
        _ trigger: BlubberSyncTrigger,
        anchor: Date,
        state: inout BlubberChannelSyncState
    ) -> BlubberSyncRequest? {
        switch trigger {
        case .loadOlder, .fillGap: return nil
        case .poll: state.pollCount += 1
        case .open: break
        }
        let since = (state.ranges.newest ?? anchor).addingTimeInterval(-self.overlap)
        return .delta(since: since, limit: self.deltaLimit)
    }

    // MARK: - Applying

    /// Folds a response into `state` and returns what to persist.
    ///
    /// `known` are the comments stored for the channel when the request went
    /// out; the refresh diff and the delta de-duplication read from it.
    public static func apply(
        _ request: BlubberSyncRequest,
        response: BlubberSyncResponse,
        known: [BlubberComment],
        state: inout BlubberChannelSyncState
    ) -> [BlubberSyncEffect] {
        if response.sortRejected {
            state.sinceInstallAnchor = response.receivedAt
            state.historyExhausted = true
            return []
        }
        let sorted = response.comments.sortedByTimeline()
        switch request {
        case let .tail(limit):
            return self.applyTail(sorted, limit: limit, known: known, state: &state)
        case let .delta(since, limit):
            return self.applyDelta(sorted, since: since, limit: limit, known: known, state: &state)
        case let .backfill(before, limit):
            return self.applyBackfill(sorted, before: before, limit: limit, state: &state)
        }
    }

    private static func applyTail(
        _ sorted: [BlubberComment],
        limit: Int,
        known: [BlubberComment],
        state: inout BlubberChannelSyncState
    ) -> [BlubberSyncEffect] {
        guard let oldest = sorted.first, let newest = sorted.last else {
            state.historyExhausted = true
            state.ranges = BlubberRangeSet()
            return known.isEmpty ? [] : [.delete(Set(known.map(\.id)))]
        }
        let complete = sorted.count < limit
        let window = self.completeWindow(of: sorted, full: !complete, openEnd: .older)
        // Only the window the page proves complete may be diffed: a known
        // message in the edge second may simply not have fit on the page.
        let windowFrom = complete ? Date.distantPast : window.from
        let serverIds = Set(sorted.map(\.id))
        let stale = known.filter { $0.mkdate >= windowFrom && serverIds.contains($0.id) == false }
        if complete {
            state.historyExhausted = true
            state.ranges = BlubberRangeSet()
        }
        state.ranges.insert(BlubberRange(from: complete ? oldest.mkdate : window.from, to: newest.mkdate))
        var effects: [BlubberSyncEffect] = [.upsert(sorted)]
        if stale.isEmpty == false { effects.append(.delete(Set(stale.map(\.id)))) }
        return effects
    }

    private static func applyDelta(
        _ sorted: [BlubberComment],
        since: Date,
        limit: Int,
        known: [BlubberComment],
        state: inout BlubberChannelSyncState
    ) -> [BlubberSyncEffect] {
        guard sorted.isEmpty == false else { return [] }
        let knownIds = Set(known.map(\.id))
        let fresh = sorted.filter { knownIds.contains($0.id) == false }
        let window = self.completeWindow(of: sorted, full: sorted.count >= limit, openEnd: .newer)
        state.ranges.insert(BlubberRange(from: since, to: max(since, window.to)))
        return fresh.isEmpty ? [] : [.upsert(fresh)]
    }

    private static func applyBackfill(
        _ sorted: [BlubberComment],
        before: Date,
        limit: Int,
        state: inout BlubberChannelSyncState
    ) -> [BlubberSyncEffect] {
        if sorted.count < limit { state.historyExhausted = true }
        guard sorted.isEmpty == false else { return [] }
        let window = self.completeWindow(of: sorted, full: sorted.count >= limit, openEnd: .older)
        state.ranges.insert(BlubberRange(from: min(window.from, before), to: before))
        return [.upsert(sorted)]
    }

    /// Which end of a page may be cut off by the page limit.
    private enum OpenEnd {
        case older, newer
    }

    /// The part of a (sorted, non-empty) page that is known to be complete.
    ///
    /// A short page is complete. A full page may have been cut inside the
    /// run of messages sharing its edge second (the oldest for `tail` and
    /// `backfill`, the newest for a forward `delta`), so that second stays
    /// outside the window and the next strict request asks for it again.
    /// Timestamps are whole seconds, so one second in is the next possible
    /// value. A page that is one single second throughout is taken as
    /// complete: nothing narrower exists to ask for, and it keeps paging
    /// from getting stuck on the same page.
    private static func completeWindow(of sorted: [BlubberComment], full: Bool, openEnd: OpenEnd) -> BlubberRange {
        let oldest = sorted[0].mkdate
        let newest = sorted[sorted.count - 1].mkdate
        guard full, oldest < newest else { return BlubberRange(from: oldest, to: newest) }
        switch openEnd {
        case .older: return BlubberRange(from: min(oldest.addingTimeInterval(1), newest), to: newest)
        case .newer: return BlubberRange(from: oldest, to: max(newest.addingTimeInterval(-1), oldest))
        }
    }

    // MARK: - Retention and unread

    /// Applies the retention rule: keep the newest `keepNewest` comments plus
    /// everything newer than `visitedAt`. Returns the IDs to delete and
    /// trims `state` so the dropped history reads as a gap again.
    public static func retain(
        _ comments: [BlubberComment],
        visitedAt: Date?,
        state: inout BlubberChannelSyncState,
        keepNewest: Int = windowLimit
    ) -> Set<String> {
        let sorted = comments.sortedByTimeline()
        var keep = Set(sorted.suffix(keepNewest).map(\.id))
        if let visitedAt {
            keep.formUnion(sorted.filter { $0.mkdate > visitedAt }.map(\.id))
        }
        // Never split one second: the trimmed window starts at the oldest
        // kept second and claims it complete, so every message of that
        // second has to stay.
        if let edge = sorted.first(where: { keep.contains($0.id) })?.mkdate {
            keep.formUnion(sorted.filter { $0.mkdate == edge }.map(\.id))
        }
        let toDelete = Set(sorted.map(\.id)).subtracting(keep)
        guard toDelete.isEmpty == false, let oldestKept = sorted.first(where: { keep.contains($0.id) }) else {
            return []
        }
        state.ranges.trim(olderThan: oldestKept.mkdate)
        state.historyExhausted = false
        return toDelete
    }

    /// Number of comments by other people newer than the local read marker.
    /// Comments by `hiddenAuthorIds` (people the user hid) never count.
    public static func unreadCount(
        in comments: [BlubberComment],
        visitedAt: Date?,
        currentUserId: String,
        hiddenAuthorIds: Set<String> = []
    ) -> Int {
        comments.reduce(into: 0) { count, comment in
            guard comment.authorId != currentUserId else { return }
            if let authorId = comment.authorId, hiddenAuthorIds.contains(authorId) { return }
            if let visitedAt, comment.mkdate <= visitedAt { return }
            count += 1
        }
    }
}
