//
//  MockBrowserAuthSession.swift
//  StudIpPlatform / Tests / Auth / Mocks
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Test mock for BrowserAuthSession. Configurable to return tokens or
//  an error – no real browser, no network dependency.
//

import Foundation
@testable import StudIpPlatform

/// Configurable BrowserAuthSession mock for `OAuth2AuthServiceAuthorizeTests`
/// and `LoginViewModelTests`. Has a call counter so tests can verify the
/// flow was triggered only once.
final class MockBrowserAuthSession: BrowserAuthSession, @unchecked Sendable {
    /// What the mock session does on the next `authorize` call.
    enum Outcome {
        case success(OAuth2Tokens)
        case failure(AuthError)
    }

    /// Currently configured behavior. `lock`-protected because multiple
    /// async tasks could access it in parallel.
    private let lock = NSLock()
    private var outcome: Outcome
    private(set) var callCount: Int = 0
    private(set) var lastConfiguration: OAuth2Configuration?
    private(set) var lastScopes: [String] = []

    init(outcome: Outcome) {
        self.outcome = outcome
    }

    func updateOutcome(_ new: Outcome) {
        self.lock.lock()
        defer { lock.unlock() }
        self.outcome = new
    }

    func authorize(
        configuration: OAuth2Configuration,
        scopes: [String]
    ) async throws -> OAuth2Tokens {
        self.lock.lock()
        self.callCount += 1
        self.lastConfiguration = configuration
        self.lastScopes = scopes
        let current = self.outcome
        self.lock.unlock()

        switch current {
        case let .success(tokens):
            return tokens
        case let .failure(error):
            throw error
        }
    }
}
