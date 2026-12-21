//
//  TokenRefreshCoordinatorTests.swift
//  StudIpPlatformTests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for the refresh lock mechanism.
//
//  Token refresh is serialized – if 5 parallel requests all see a 401
//  and trigger a refresh, only **one** real network call must hit the
//  token endpoint, not five.
//

@testable import StudIpPlatform
import XCTest

final class TokenRefreshCoordinatorTests: XCTestCase {
    // MARK: - Sequential refreshes return fresh tokens each time

    /// Sequential calls invoke the provider once each.
    func test_coordinator_sequentialRefreshes() async throws {
        let counter = CallCounter()
        let coordinator = TokenRefreshCoordinator()

        let provider: @Sendable () async throws -> OAuth2Tokens = {
            await counter.increment()
            return await Self.makeTokens(accessToken: "refreshed_\(counter.count)")
        }

        let result1 = try await coordinator.refresh(orgId: "nord", performing: provider)
        let result2 = try await coordinator.refresh(orgId: "nord", performing: provider)

        XCTAssertEqual(result1.accessToken, "refreshed_1")
        XCTAssertEqual(result2.accessToken, "refreshed_2")
        let count = await counter.count
        XCTAssertEqual(count, 2)
    }

    // MARK: - Concurrent refreshes for the SAME org → 1 network call

    /// 10 parallel refresh requests for the same org → the provider is
    /// invoked only once and all requests get the same token back.
    func test_coordinator_concurrentRefreshesForSameOrgCoalesce() async throws {
        let counter = CallCounter()
        let gate = Gate()
        let coordinator = TokenRefreshCoordinator()

        let provider: @Sendable () async throws -> OAuth2Tokens = {
            await counter.increment()
            // Hold the refresh open until every other caller has joined it.
            await gate.enter()
            return Self.makeTokens(accessToken: "shared_refresh_token")
        }

        let results = try await withThrowingTaskGroup(of: OAuth2Tokens.self) { group in
            for _ in 0 ..< 10 {
                group.addTask {
                    try await coordinator.refresh(orgId: "nord", performing: provider)
                }
            }
            await Self.waitUntil { await coordinator.joinedCallCount == 9 }
            await gate.open()
            var tokens: [OAuth2Tokens] = []
            for try await result in group {
                tokens.append(result)
            }
            return tokens
        }

        XCTAssertEqual(results.count, 10)
        for token in results {
            XCTAssertEqual(
                token.accessToken,
                "shared_refresh_token",
                "All 10 requests must receive the same coalesced token"
            )
        }
        let count = await counter.count
        XCTAssertEqual(count, 1, "Provider must be invoked only once, not 10x – lock mechanism active")
    }

    // MARK: - Concurrent refreshes for DIFFERENT orgs → independent

    /// Refresh requests for different orgs run in parallel – no
    /// cross-tenant lock.
    func test_coordinator_concurrentRefreshesForDifferentOrgsAreIndependent() async throws {
        let counter = CallCounter()
        let gate = Gate()
        let coordinator = TokenRefreshCoordinator()

        let provider: @Sendable () async throws -> OAuth2Tokens = {
            await counter.increment()
            await gate.enter()
            return await Self.makeTokens(accessToken: "tok_\(counter.count)")
        }

        async let resultA = coordinator.refresh(orgId: "nord", performing: provider)
        async let resultB = coordinator.refresh(orgId: "tu-sued", performing: provider)

        // Both refreshes are in flight at the same time: no shared lock.
        await Self.waitUntil { await gate.enteredCount == 2 }
        await gate.open()
        _ = try await (resultA, resultB)

        let count = await counter.count
        XCTAssertEqual(
            count,
            2,
            "Different orgs → 2 provider calls (no shared lock)"
        )
    }

    // MARK: - Error propagation

    /// When the provider throws, the error propagates to all waiting
    /// callers of the same org.
    func test_coordinator_errorPropagatesToAllWaiters() async {
        let coordinator = TokenRefreshCoordinator()
        let gate = Gate()

        struct StubError: Error, Equatable {}
        let provider: @Sendable () async throws -> OAuth2Tokens = {
            await gate.enter()
            throw StubError()
        }

        await withTaskGroup(of: Bool.self) { group in
            for _ in 0 ..< 5 {
                group.addTask {
                    do {
                        _ = try await coordinator.refresh(orgId: "nord", performing: provider)
                        return false
                    } catch is StubError {
                        return true
                    } catch {
                        return false
                    }
                }
            }
            await Self.waitUntil { await coordinator.joinedCallCount == 4 }
            await gate.open()
            var allErrored = true
            for await caughtStubError in group {
                if !caughtStubError { allErrored = false }
            }
            XCTAssertTrue(allErrored, "All 5 callers must receive the StubError")
        }
    }

    // MARK: - Helpers

    /// Suspends until `condition` holds, yielding instead of sleeping.
    private static func waitUntil(_ condition: @Sendable () async -> Bool) async {
        while await condition() == false {
            await Task.yield()
        }
    }

    private static func makeTokens(accessToken: String) -> OAuth2Tokens {
        OAuth2Tokens(
            accessToken: accessToken,
            refreshToken: "refresh_for_\(accessToken)",
            expiresAt: Date(timeIntervalSinceNow: 3_600),
            scope: ["openid"]
        )
    }
}

/// Sendable counter for the parallel tests (instead of a `var counter = 0`
/// closure capture, which strict concurrency `targeted` would complain about).
private actor CallCounter {
    private(set) var count = 0
    func increment() {
        self.count += 1
    }
}

/// Holds callers until the test opens it; counts who has arrived.
private actor Gate {
    private(set) var enteredCount = 0
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func enter() async {
        self.enteredCount += 1
        guard self.isOpen == false else { return }
        await withCheckedContinuation { self.waiters.append($0) }
    }

    func open() {
        self.isOpen = true
        self.waiters.forEach { $0.resume() }
        self.waiters.removeAll()
    }
}
