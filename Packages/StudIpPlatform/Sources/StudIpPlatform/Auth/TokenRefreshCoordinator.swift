//
//  TokenRefreshCoordinator.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Lock mechanism for token refresh.
//
//  Token refresh is serialized. If 5 parallel API calls see a 401 and
//  trigger a refresh, only ONE network call to the token endpoint must
//  run – the other 4 wait on the result and receive the freshly minted
//  token.
//
//  Architecture: per organization ID the coordinator holds a
//  `Task<Tokens, Error>?`. The first request starts the task;
//  subsequent requests during its lifetime wait on it. After completion
//  the task is removed – the next real request starts a new one.
//

import Foundation

/// Serializes refresh requests per organization.
///
/// **Lock granularity:** per `orgId`. Refreshes for different orgs
/// run in parallel (no cross-tenant blocking).
///
/// **Error behavior:** if the provider throws, the error is propagated
/// to all waiting callers of the same org; the task is removed and the
/// next request starts a new one.
public actor TokenRefreshCoordinator {
    /// Per orgId, the in-flight refresh task + a generation id so cleanup only
    /// removes the entry it actually started (not one a later caller replaced).
    private var inFlight: [String: (id: UUID, task: Task<OAuth2Tokens, Error>)] = [:]

    /// Number of calls that joined an in-flight refresh instead of starting
    /// one. Lets tests wait for coalescing without timing assumptions.
    private(set) var joinedCallCount = 0

    /// Creates a coordinator with no in-flight refreshes.
    public init() {}

    /// Removes the in-flight entry for [orgId] iff it is still the one tagged
    /// [id]. Called by the task itself on completion, before its value is
    /// published – independent of any awaiter's cancellation.
    private func clear(orgId: String, id: UUID) {
        if self.inFlight[orgId]?.id == id { self.inFlight[orgId] = nil }
    }

    /// Performs a refresh or joins an in-flight one.
    ///
    /// - Parameters:
    ///   - orgId: Organization to refresh.
    ///   - provider: Closure that issues the actual HTTP POST to the token
    ///                 endpoint and returns new tokens. Invoked only when no
    ///                 refresh is currently running for this org.
    /// - Returns: The new tokens (either from this provider call or from the
    ///            in-flight task).
    /// - Throws: Whatever the provider throws. Cancellation propagates.
    public func refresh(
        orgId: String,
        performing provider: @Sendable @escaping () async throws -> OAuth2Tokens
    ) async throws -> OAuth2Tokens {
        // If a refresh is already running for this org: attach to it
        if let running = inFlight[orgId] {
            self.joinedCallCount += 1
            return try await running.task.value
        }

        // Otherwise: start a new task and register it in the in-flight dictionary
        let id = UUID()
        // The task clears its own entry before its value becomes visible, so a
        // caller that has the result can never join the finished refresh.
        // It is unstructured: a cancelled first caller does not cancel it.
        let task = Task<OAuth2Tokens, Error> {
            defer { self.clear(orgId: orgId, id: id) }
            return try await provider()
        }
        self.inFlight[orgId] = (id, task)

        return try await task.value
    }
}
