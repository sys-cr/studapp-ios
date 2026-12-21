//
//  TokenStorage.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Token-storage protocol.
//
//  Production implementation: KeychainTokenStorage (iOS Keychain).
//  Test implementations: in-memory fakes provided by test suites.
//

import Foundation

/// Persists OAuth 2.0 token bundles per organization.
///
/// Tenant isolation is mandatory: tokens for org A must never be
/// returned on a lookup for org B.
///
/// Token-storage constraint:
/// - iOS: Keychain with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`
/// - `Service` = `orgId`, `Account` = `tokens.sub` (or `"primary"` default)
public protocol TokenStorage: Sendable {
    /// Saves (or overwrites) tokens for an organization.
    ///
    /// - Parameters:
    ///   - tokens: The token bundle to store
    ///   - orgId: Slug of the organization (`Organization.id`)
    /// - Throws: `AuthError` on storage errors (Keychain OSStatus ≠ errSecSuccess).
    func saveTokens(_ tokens: OAuth2Tokens, for orgId: String) async throws

    /// Loads the most recently stored tokens for an organization.
    ///
    /// - Parameter orgId: Slug of the organization
    /// - Returns: Token bundle, or `nil` if none are stored.
    /// - Throws: `AuthError` on storage errors.
    func loadTokens(for orgId: String) async throws -> OAuth2Tokens?

    /// Deletes all tokens for an organization. Idempotent – `delete` for a
    /// non-existent org does not throw.
    func deleteTokens(for orgId: String) async throws
}
