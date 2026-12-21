//
//  KeychainTokenStorage.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Keychain-backed token storage.
//
//  Constraints:
//      Keychain with kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
//                 Service = orgId, Account = sub claim
//      Tenant isolation: exactly one entry per orgId, no cross-org
//                 lookup possible
//

import Foundation
import Security

/// Stores OAuth 2.0 tokens in the iOS Keychain.
///
/// Service name convention:
/// - `kSecAttrService`     = `"de.studapp2.open.tokens.<orgId>"`
/// - `kSecAttrAccount`     = `tokens.sub` (or `"primary"` if no sub)
/// - `kSecAttrAccessible`  = `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`
///
/// - `kSecAttrAccessGroup` = the shared group, when one is configured
///
/// The stored value is the JSON representation of OAuth2Tokens as
/// UTF-8 bytes.
///
/// The app and its File Provider extension read the same items through the
/// shared access group `<team>.de.studapp2.open`. Items written before the
/// group was named explicitly already live there: it is the first entry of
/// the app's `keychain-access-groups` and therefore its default group.
public actor KeychainTokenStorage: TokenStorage {
    private static let servicePrefix = "de.studapp2.open.tokens."
    private static let defaultAccount = "primary"

    /// Info.plist key carrying `$(AppIdentifierPrefix)de.studapp2.open`.
    static let accessGroupInfoKey = "StudAppKeychainAccessGroup"

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let accessGroup: String?

    /// Creates a Keychain-backed token storage.
    ///
    /// - Parameter accessGroup: Keychain access group for every query;
    ///   `nil` uses the process's default group (tests, unsigned hosts).
    public init(accessGroup: String? = nil) {
        self.accessGroup = accessGroup
    }

    /// The shared access group from the bundle's Info.plist, `nil` when it is
    /// missing or the build did not resolve the team prefix.
    public static func sharedAccessGroup(bundle: Bundle = .main) -> String? {
        self.validatedAccessGroup(bundle.object(forInfoDictionaryKey: self.accessGroupInfoKey) as? String)
    }

    static func validatedAccessGroup(_ raw: String?) -> String? {
        guard let raw, raw.isEmpty == false, raw.hasPrefix(".") == false, raw.contains("$(") == false else {
            return nil
        }
        return raw
    }

    /// Class, service and – when configured – access group of every query.
    static func baseQuery(service: String, accessGroup: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    // MARK: - TokenStorage

    /// Encodes the tokens and saves or overwrites them in the Keychain entry for `orgId`.
    public func saveTokens(_ tokens: OAuth2Tokens, for orgId: String) async throws {
        let data = try encoder.encode(tokens)
        let service = Self.serviceName(for: orgId)
        let account = tokens.sub ?? Self.defaultAccount

        // Update in place: a refresh rewrites the item atomically, so the
        // File Provider extension reading the same group never sees a
        // moment without tokens (delete-then-add left such a gap, and the
        // extension reported the user as signed out). Account and data are
        // updated together – a sign-in with another account reuses the one
        // item of the org.
        let serviceQuery = Self.baseQuery(service: service, accessGroup: self.accessGroup)
        let attributes: [String: Any] = [
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        switch Self.itemCount(matching: serviceQuery) {
        case 0:
            try self.add(attributes, to: serviceQuery, orgId: orgId)
        case 1:
            let status = SecItemUpdate(serviceQuery as CFDictionary, attributes as CFDictionary)
            guard status == errSecSuccess else {
                // E.g. a locked device: the stored tokens stay as they are –
                // still valid for the next attempt.
                throw AuthError.malformedResponse(
                    reason: "Keychain SecItemUpdate OSStatus \(status) for orgId \(orgId)"
                )
            }
        default:
            // More than one item under the service (left by an older build
            // across a reinstall). Collapse to exactly one – `loadTokens`
            // matches on the service alone and must not pick an undefined
            // one. Rare, so the short gap of delete-then-add is acceptable.
            Self.deleteAll(matching: serviceQuery)
            try self.add(attributes, to: serviceQuery, orgId: orgId)
        }
    }

    /// Number of items the query matches.
    private static func itemCount(matching query: [String: Any]) -> Int {
        var countQuery = query
        countQuery[kSecMatchLimit as String] = kSecMatchLimitAll
        countQuery[kSecReturnAttributes as String] = true
        var items: CFTypeRef?
        guard SecItemCopyMatching(countQuery as CFDictionary, &items) == errSecSuccess else { return 0 }
        return (items as? [[String: Any]])?.count ?? 1
    }

    /// Deletes every item the query matches. The file-based macOS keychain
    /// removes one match per call, the iOS keychain all of them.
    private static func deleteAll(matching query: [String: Any]) {
        var budget = 16
        while budget > 0, SecItemDelete(query as CFDictionary) == errSecSuccess {
            budget -= 1
        }
    }

    private func add(_ attributes: [String: Any], to serviceQuery: [String: Any], orgId: String) throws {
        let addQuery = serviceQuery.merging(attributes) { _, new in new }
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw AuthError.malformedResponse(
                reason: "Keychain SecItemAdd OSStatus \(status) for orgId \(orgId)"
            )
        }
    }

    /// Loads the stored tokens for `orgId`, or `nil` if none exist.
    public func loadTokens(for orgId: String) async throws -> OAuth2Tokens? {
        let service = Self.serviceName(for: orgId)
        var query = Self.baseQuery(service: service, accessGroup: self.accessGroup)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = true

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        switch status {
        case errSecSuccess:
            guard let data = item as? Data else {
                throw AuthError.malformedResponse(
                    reason: "Keychain returned non-Data item for orgId \(orgId)"
                )
            }
            return try self.decoder.decode(OAuth2Tokens.self, from: data)

        case errSecItemNotFound:
            return nil

        default:
            throw AuthError.malformedResponse(
                reason: "Keychain SecItemCopyMatching OSStatus \(status) for orgId \(orgId)"
            )
        }
    }

    /// Deletes all stored tokens for `orgId` from the Keychain.
    public func deleteTokens(for orgId: String) async throws {
        let service = Self.serviceName(for: orgId)
        let query = Self.baseQuery(service: service, accessGroup: self.accessGroup)

        let status = SecItemDelete(query as CFDictionary)
        // errSecItemNotFound is OK (idempotent).
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AuthError.malformedResponse(
                reason: "Keychain SecItemDelete OSStatus \(status) for orgId \(orgId)"
            )
        }

        // Debug-only post-delete verification: ensure no record remains
        // under the org-scoped service. Catches the rare case where
        // `SecItemDelete` reports success but a duplicate under a
        // different attribute set survives. Production builds skip this
        // (extra round trip is wasted on the happy path).
        #if DEBUG
            let verifyStatus = SecItemCopyMatching(query as CFDictionary, nil)
            assert(
                verifyStatus == errSecItemNotFound,
                "KeychainTokenStorage.deleteTokens did not remove all items; "
                    + "SecItemCopyMatching OSStatus=\(verifyStatus) for orgId=\(orgId)"
            )
        #endif
    }

    // MARK: - Private

    private static func serviceName(for orgId: String) -> String {
        self.servicePrefix + orgId
    }
}
