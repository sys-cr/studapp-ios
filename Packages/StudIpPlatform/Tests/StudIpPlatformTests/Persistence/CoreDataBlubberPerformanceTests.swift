//
// CoreDataBlubberPerformanceTests.swift
// StudIpPlatform / Tests / Persistence
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// The cost of a chat channel the size of the seeded reference channel
// (12 000 messages). What is measured here is the client side of the
// budget: reading a window out of the store, applying a delta, and the
// retention pass.
//
// These are recorded measurements, not assertions about a wall-clock
// budget: a shared CI machine says nothing about a phone. The budget
// applies to real hardware.
//
// iOS-only gate: Core Data in SPM on the macOS host does not currently
// run stably with our `Bundle.module` path.
//

#if os(iOS)

    import StudIpCore
    @testable import StudIpPlatform
    import XCTest

    final class CoreDataBlubberPerformanceTests: XCTestCase {
        /// Size of the seeded reference channel on the demo instance.
        private static let channelSize = 12_000
        private static let orgId = "dev"
        private static let threadId = "perf"
        private static let start = Date(timeIntervalSince1970: 1_700_000_000)

        private var controller: PersistenceController!
        private var comments: CoreDataBlubberCommentRepository!

        override func setUp() async throws {
            try await super.setUp()
            self.controller = PersistenceController(inMemory: true)
            self.comments = CoreDataBlubberCommentRepository(controller: self.controller)
            let threads = CoreDataBlubberThreadRepository(controller: self.controller)
            try await threads.upsertAll([self.thread()])
            try await self.comments.upsertAll(Self.messages(count: Self.channelSize))
        }

        override func tearDown() async throws {
            self.comments = nil
            self.controller = nil
            try await super.tearDown()
        }

        /// Opening a channel: the newest window, the query the channel view
        /// runs first. Budget on device: under 150 ms.
        func test_measure_openChannel_readsNewestWindow() {
            self.measure {
                let expectation = expectation(description: "window")
                Task {
                    _ = try? await self.comments.window(
                        threadId: Self.threadId, orgId: Self.orgId, before: nil, limit: 50
                    )
                    expectation.fulfill()
                }
                self.wait(for: [expectation], timeout: 10)
            }
        }

        /// Paging backwards through history, one window at a time.
        func test_measure_loadOlder_readsWindowBeforeCursor() {
            let cursor = Self.start.addingTimeInterval(Double(Self.channelSize) / 2 * 60)
            self.measure {
                let expectation = expectation(description: "backfill")
                Task {
                    _ = try? await self.comments.window(
                        threadId: Self.threadId, orgId: Self.orgId, before: cursor, limit: 50
                    )
                    expectation.fulfill()
                }
                self.wait(for: [expectation], timeout: 10)
            }
        }

        /// A poll that brings 200 new messages: the largest delta the sync
        /// engine asks for. Budget on device: under 300 ms.
        func test_measure_applyDelta_upsertsFullPage() {
            let delta = Self.messages(count: 200, startingAt: Self.channelSize)
            self.measure {
                let expectation = expectation(description: "delta")
                Task {
                    try? await self.comments.upsertAll(delta)
                    expectation.fulfill()
                }
                self.wait(for: [expectation], timeout: 10)
            }
        }

        /// The retention pass that runs when a channel closes: it reads the
        /// whole channel to decide what to drop, so it is the one routine
        /// that scales with the channel rather than with the window.
        func test_measure_retention_decidesWhatToKeep() async throws {
            let all = try await self.comments.all(threadId: Self.threadId, orgId: Self.orgId)
            var state = BlubberChannelSyncState()
            self.measure {
                var pass = state
                _ = BlubberChannelSyncEngine.retain(all, visitedAt: nil, state: &pass)
            }
            state.pollCount = 0
        }

        /// Text payload a channel of this size carries, as the input to the
        /// memory budget. Core Data's own overhead on top of it is what the
        /// device run reports; this is the part that is deterministic.
        func test_payload_ofSeededChannel() async throws {
            let count = try await self.comments.count(threadId: Self.threadId, orgId: Self.orgId)
            XCTAssertEqual(count, Self.channelSize)

            let all = try await self.comments.all(threadId: Self.threadId, orgId: Self.orgId)
            let bytes = all.reduce(0) { sum, comment in
                sum + comment.bodyHtml.utf8.count + comment.bodyPlain.utf8.count
                    + comment.contentRaw.utf8.count + (comment.authorName?.utf8.count ?? 0)
            }
            let perMessage = bytes / max(all.count, 1)
            XCTContext.runActivity(named: "payload") { activity in
                activity.add(XCTAttachment(string: "total=\(bytes) B, perMessage=\(perMessage) B"))
            }
            // Three stored forms per message; the budget is the retained
            // window, not the channel, so this is a ceiling, not a load.
            XCTAssertLessThan(perMessage, 4_096)
        }

        // MARK: - Fixture

        private func thread() -> BlubberThread {
            BlubberThread(
                id: Self.threadId,
                orgId: Self.orgId,
                contextType: .course,
                contextId: "course-perf",
                name: "Referenzkanal",
                bodyHtml: nil,
                isCommentable: true,
                isWritable: false,
                isFollowed: true,
                latestActivity: Self.start.addingTimeInterval(Double(Self.channelSize) * 60),
                mkdate: Self.start,
                chdate: Self.start,
                serverUnseenCount: nil,
                localVisitedAt: nil
            )
        }

        /// Messages one minute apart, with a body in the size range the
        /// seeded channel produced (roughly 1 KB per message on the wire).
        private static func messages(count: Int, startingAt offset: Int = 0) -> [BlubberComment] {
            let filler = String(repeating: "Lorem ipsum dolor sit amet. ", count: 12)
            return (0 ..< count).map { index in
                let stamp = self.start.addingTimeInterval(Double(offset + index) * 60)
                let text = "Nachricht \(offset + index). \(filler)"
                return BlubberComment(
                    id: "c\(offset + index)",
                    orgId: self.orgId,
                    threadId: self.threadId,
                    authorId: "u\(index % 20)",
                    authorName: "Person \(index % 20)",
                    bodyHtml: "<p>\(text)</p>",
                    bodyPlain: text,
                    contentRaw: text,
                    isWritable: index % 20 == 0,
                    mkdate: stamp,
                    chdate: stamp
                )
            }
        }
    }

#endif
