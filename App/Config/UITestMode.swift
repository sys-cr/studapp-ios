// UITestMode.swift
// App
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Deterministic harness switch for the accessibility UI tests.
// `StudAppAccessibilityTests` launches the app with
// `--ui-test-mode=accessibility_audit`; the DI factory then swaps the
// two stateful stores for ephemeral ones so a cached login on the
// simulator can never leak into the test run: the audit always starts
// on the logged-out login surface with the dev org directory.

import Foundation
import StudIpPlatform

/// Launch-argument switch read once at DI-graph construction.
enum UITestMode {
    /// `true` when the current process was launched by the
    /// accessibility UI test runner.
    /// Always `false` in release builds, so a launch argument cannot swap
    /// the stores of a shipped app.
    static var isAccessibilityAudit: Bool {
        #if DEBUG
            ProcessInfo.processInfo.arguments.contains("--ui-test-mode=accessibility_audit")
        #else
            false
        #endif
    }

    /// `true` when the runner asked for the signed-in variant of the
    /// audit: same ephemeral stores, but seeded with a session and a
    /// little content so the surfaces behind the login can be audited.
    /// Always `false` in release builds.
    static var isSeededSession: Bool {
        #if DEBUG
            ProcessInfo.processInfo.arguments.contains("--ui-test-mode=seeded_session")
        #else
            false
        #endif
    }

    /// Either variant swaps the stateful stores for ephemeral ones.
    static var isUITest: Bool {
        self.isAccessibilityAudit || self.isSeededSession
    }
}

/// Token store that never touches the Keychain: starts empty (no
/// cached session) and keeps anything saved during the run in memory
/// only. Used exclusively by the accessibility-audit UI test mode.
actor EphemeralTokenStorage: TokenStorage {
    private var tokens: [String: OAuth2Tokens] = [:]

    func saveTokens(_ tokens: OAuth2Tokens, for orgId: String) async throws {
        self.tokens[orgId] = tokens
    }

    func loadTokens(for orgId: String) async throws -> OAuth2Tokens? {
        self.tokens[orgId]
    }

    func deleteTokens(for orgId: String) async throws {
        self.tokens[orgId] = nil
    }
}
