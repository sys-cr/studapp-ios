// BlubberPagingPropertyTests.swift
// StudIpCoreTests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// ``BlubberChannelSyncEngine`` against a simulated Stud.IP that pages with
// strict `filter[before]` / `filter[since]` on whole-second timestamps –
// and a channel where many messages share one second (a bot, an import, a
// busy lecture). The examples in `BlubberChannelSyncEngineTests` use one
// message per minute; equal timestamps at a page boundary are exactly the
// case they cannot show. Properties:
//   1. Complete: open, load older until the start, fill every gap → the
//      local store holds every server message.
//   2. Honest ranges: every message inside a window marked complete is stored.
//   3. No false deletions: a refresh never deletes a message the server has.

@testable import StudIpCore
import XCTest

final class BlubberPagingPropertyTests: StudIpTestCase {
    private typealias Engine = BlubberChannelSyncEngine
    private typealias F = BlubberFixtures

    func test_property_fullHistoryLoadsEveryMessage_evenWithEqualTimestamps() {
        self.forAll(cases: 12) { rng, label in
            let server = SimulatedChannel(comments: self.randomChannel(using: &rng))
            var client = SimulatedClient()

            client.run(.open, against: server)
            client.loadEverything(from: server)

            XCTAssertEqual(client.store.keys.sorted(), server.ids.sorted(), "\(label) missing messages")
            XCTAssertEqual(client.deleted.intersection(server.ids), [], label)
            self.assertRangesHonest(client, server, label)
        }
    }

    func test_property_pollsAndRefreshesNeverLoseOrDeleteMessages() {
        self.forAll(cases: 12) { rng, label in
            var server = SimulatedChannel(comments: self.randomChannel(using: &rng))
            var client = SimulatedClient()
            client.run(.open, against: server)
            client.loadEverything(from: server)

            // New messages keep arriving, often in the same second as the
            // newest known one; every fifth poll is a window refresh.
            for round in 0 ..< 12 {
                server.comments += self.burst(after: server.newest, round: round, using: &rng)
                client.run(.poll, against: server)
                XCTAssertEqual(client.deleted.intersection(server.ids), [], "\(label) round \(round)")
                self.assertRangesHonest(client, server, "\(label) round \(round)")
            }
            client.loadEverything(from: server)
            client.run(.poll, against: server)
            XCTAssertEqual(client.store.keys.sorted(), server.ids.sorted(), label)
        }
    }

    func test_property_retentionNeverLeavesAHoleInsideAKnownWindow() {
        self.forAll(cases: 12) { rng, label in
            let server = SimulatedChannel(comments: self.randomChannel(using: &rng))
            var client = SimulatedClient()
            client.run(.open, against: server)
            client.loadEverything(from: server)

            let dropped = Engine.retain(Array(client.store.values), visitedAt: nil, state: &client.state)
            dropped.forEach { client.store[$0] = nil }
            self.assertRangesHonest(client, server, label)

            // What retention dropped comes back through the normal paths.
            client.loadEverything(from: server)
            XCTAssertEqual(client.store.keys.sorted(), server.ids.sorted(), label)
        }
    }

    // MARK: - Helpers

    private func assertRangesHonest(_ client: SimulatedClient, _ server: SimulatedChannel, _ label: String) {
        let missing = server.comments.filter { comment in
            client.state.ranges.ranges.contains { $0.contains(comment.mkdate) } && client.store[comment.id] == nil
        }
        XCTAssertEqual(missing.map(\.id), [], "\(label): inside a complete window but not stored")
    }

    /// 1–250 messages over a few distinct seconds, so pages of 50 regularly
    /// end inside a run of equal timestamps. No second holds more than one
    /// page: with a strict `before` filter a larger run cannot be paged at
    /// all, whatever the client does.
    private func randomChannel(using rng: inout SeededGenerator) -> [BlubberComment] {
        let seconds = Int.random(in: 1 ... 40, using: &rng)
        var perSecond = [Int](repeating: 0, count: seconds)
        var comments: [BlubberComment] = []
        for index in 0 ..< Int.random(in: 1 ... 250, using: &rng) {
            let second = Int.random(in: 0 ..< seconds, using: &rng)
            guard perSecond[second] < Engine.windowLimit else { continue }
            perSecond[second] += 1
            comments.append(F.comment("m\(index)", mkdate: F.at(Double(10_000 - second * 7))))
        }
        return comments
    }

    private func burst(after newest: Date, round: Int, using rng: inout SeededGenerator) -> [BlubberComment] {
        (0 ..< Int.random(in: 0 ... 30, using: &rng)).map { index in
            let offset = rng.chance(0.5) ? 0 : Double(Int.random(in: 1 ... 3, using: &rng))
            return F.comment("r\(round)-\(index)", mkdate: newest.addingTimeInterval(offset))
        }
    }
}

// MARK: - Simulation

/// A channel on the server; answers the way Stud.IP 6.2 does – strict
/// bounds, whole seconds, a page limit, ties in id order.
private struct SimulatedChannel {
    var comments: [BlubberComment]

    var ids: Set<String> {
        Set(self.comments.map(\.id))
    }

    var newest: Date {
        self.comments.map(\.mkdate).max() ?? BlubberFixtures.now
    }

    func answer(_ request: BlubberSyncRequest) -> BlubberSyncResponse {
        let ascending = self.comments.sortedByTimeline()
        let page: [BlubberComment]
        let limit: Int
        switch request {
        case let .tail(pageLimit):
            limit = pageLimit
            page = Array(ascending.reversed().prefix(pageLimit))
        case let .delta(since, pageLimit):
            limit = pageLimit
            let bound = Self.wire(since)
            page = Array(ascending.filter { $0.mkdate > bound }.prefix(pageLimit))
        case let .backfill(before, pageLimit):
            limit = pageLimit
            let bound = Self.wire(before)
            page = Array(ascending.reversed().filter { $0.mkdate < bound }.prefix(pageLimit))
        }
        return BlubberSyncResponse(comments: page, requestedLimit: limit, receivedAt: self.newest)
    }

    /// The filter goes over the wire as ISO 8601 without fractions.
    private static func wire(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }
}

private struct SimulatedClient {
    var store: [String: BlubberComment] = [:]
    var state = BlubberChannelSyncState()
    var deleted: Set<String> = []

    @discardableResult
    mutating func run(_ trigger: BlubberSyncTrigger, against server: SimulatedChannel) -> Bool {
        guard let request = BlubberChannelSyncEngine.plan(trigger, state: &self.state) else { return false }
        let effects = BlubberChannelSyncEngine.apply(
            request,
            response: server.answer(request),
            known: Array(self.store.values),
            state: &self.state
        )
        for effect in effects {
            switch effect {
            case let .upsert(comments):
                comments.forEach { self.store[$0.id] = $0 }
            case let .delete(ids):
                ids.forEach { self.store[$0] = nil }
                self.deleted.formUnion(ids)
            }
        }
        return true
    }

    /// Scrolls to the very beginning and taps every gap row, with a bound
    /// so a paging bug shows up as a failure rather than a hang.
    mutating func loadEverything(from server: SimulatedChannel) {
        for _ in 0 ..< 100 {
            guard self.run(.loadOlder, against: server) else { break }
        }
        for _ in 0 ..< 100 {
            guard let gap = self.state.ranges.gaps().first else { break }
            self.run(.fillGap(before: gap.to), against: server)
        }
    }
}
