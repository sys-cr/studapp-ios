//
// ICalKeyStore.swift
// StudIpPlatform / Auth
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Keychain persistence of the Stud.IP iCal key for "Subscribe to
// personal calendar".
//
// Stud.IP background:
// The iCal key is an 8-character token that the user activates in
// `dispatch.php/calendar/calendar/publish`. It acts as a non-expiring
// bearer token against `dispatch.php/ical/index/<KEY>`.
// Anyone who knows the key can read the calendar – therefore Keychain
// instead of UserDefaults, same convention as OAuth token storage.
//
// Key schema (Keychain):
// - kSecAttrService = "de.studapp2.open.ical.keys"
// - kSecAttrAccount = `orgId` (systemic tenant binding)
// - kSecAttrAccessGroup = the app-private group `<team>.de.studapp2.open.private`
// - data value = UTF-8 string of the key (8 chars, alphanumeric)
//
// Access group: the app's default group is the one it shares with the File
// Provider extension (for the OAuth tokens). The extension never needs the
// calendar key, so it lives in a group only the app holds; keys written
// into the shared group by earlier builds are moved over on first use.
//

import Foundation
import Security

/// Stores the Stud.IP iCal key per `orgId` in the Keychain.
///
/// `@unchecked Sendable`: stateless; the Keychain API is thread-safe.
public final class ICalKeyStore: @unchecked Sendable {
    // MARK: - Constants

    private static let service = "de.studapp2.open.ical.keys"

    /// Info.plist key carrying `$(AppIdentifierPrefix)de.studapp2.open.private`.
    static let privateAccessGroupInfoKey = "StudAppPrivateKeychainAccessGroup"

    /// Group the key is written to; `nil` = the process's default group.
    private let accessGroup: String?

    // MARK: - Init

    /// Creates a stateless Keychain-backed iCal key store.
    ///
    /// - Parameter accessGroup: Group for new items – the app-private one in
    ///   production (``privateAccessGroup(bundle:)``). `nil` keeps the
    ///   default group (tests, unsigned hosts).
    public init(accessGroup: String? = nil) {
        self.accessGroup = accessGroup
    }

    /// The app-private access group from the bundle's Info.plist, `nil` when
    /// it is missing or the build did not resolve the team prefix.
    public static func privateAccessGroup(bundle: Bundle = .main) -> String? {
        KeychainTokenStorage.validatedAccessGroup(
            bundle.object(forInfoDictionaryKey: self.privateAccessGroupInfoKey) as? String
        )
    }

    // MARK: - API

    /// Saves or overwrites the iCal key for the given `orgId`.
    public func save(_ key: String, forOrgId orgId: String) throws {
        guard let data = key.data(using: .utf8) else {
            throw ICalKeyStoreError.encodingFailed
        }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            // Device-bound: this long-lived iCal bearer must not sync to iCloud
            // Keychain or migrate via encrypted backup (matches KeychainTokenStorage).
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = self.upsert(attributes, forOrgId: orgId, accessGroup: self.accessGroup)
        if status == errSecMissingEntitlement, self.accessGroup != nil {
            // A build whose profile lacks the private group still works –
            // in the default group, as before.
            try Self.check(self.upsert(attributes, forOrgId: orgId, accessGroup: nil))
            return
        }
        try Self.check(status)
        // A copy an earlier build left in the shared group must not outlive
        // the move.
        self.deleteOutsidePrivateGroup(forOrgId: orgId)
    }

    /// Reads the iCal key for the given `orgId`. Returns `nil` if no key
    /// is stored. A key still in the shared group (written by an earlier
    /// build) is moved into the private group on the way.
    public func load(forOrgId orgId: String) -> String? {
        var query = Self.itemQuery(forOrgId: orgId, accessGroup: nil)
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let attributes = item as? [String: Any],
              let data = attributes[kSecValueData as String] as? Data,
              let key = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        if let target = self.accessGroup, attributes[kSecAttrAccessGroup as String] as? String != target {
            try? self.save(key, forOrgId: orgId)
        }
        return key
    }

    /// Moves every key an earlier build stored in the shared group into the
    /// private one. Called once per launch; cheap when nothing is left.
    public func migrateToPrivateGroup() {
        guard self.accessGroup != nil else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var items: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &items) == errSecSuccess,
              let list = items as? [[String: Any]]
        else { return }
        for attributes in list where attributes[kSecAttrAccessGroup as String] as? String != self.accessGroup {
            guard let orgId = attributes[kSecAttrAccount as String] as? String else { continue }
            _ = self.load(forOrgId: orgId)
        }
    }

    /// Deletes the iCal key for the given `orgId` – in every group the app
    /// can reach, so a copy in the shared group goes too. Idempotent
    /// (no-op if nothing was stored).
    public func delete(forOrgId orgId: String) throws {
        let status = SecItemDelete(Self.itemQuery(forOrgId: orgId, accessGroup: nil) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ICalKeyStoreError.unhandledStatus(status)
        }
    }

    // MARK: - Keychain

    /// Without a group the query matches the item in every group the app
    /// belongs to.
    private static func itemQuery(forOrgId orgId: String, accessGroup: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: self.service,
            kSecAttrAccount as String: orgId
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    /// Update-or-add of the org's item in `accessGroup`.
    private func upsert(_ attributes: [String: Any], forOrgId orgId: String, accessGroup: String?) -> OSStatus {
        let query = Self.itemQuery(forOrgId: orgId, accessGroup: accessGroup)
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        guard updateStatus == errSecItemNotFound else { return updateStatus }
        return SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
    }

    /// Removes the org's items outside the private group.
    private func deleteOutsidePrivateGroup(forOrgId orgId: String) {
        guard let target = self.accessGroup else { return }
        var query = Self.itemQuery(forOrgId: orgId, accessGroup: nil)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var items: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &items) == errSecSuccess,
              let list = items as? [[String: Any]]
        else { return }
        for attributes in list {
            guard let group = attributes[kSecAttrAccessGroup as String] as? String, group != target else { continue }
            SecItemDelete(Self.itemQuery(forOrgId: orgId, accessGroup: group) as CFDictionary)
        }
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw ICalKeyStoreError.unhandledStatus(status) }
    }
}

// MARK: - Errors

/// Errors thrown by ``ICalKeyStore`` Keychain operations.
public enum ICalKeyStoreError: Error, Sendable, Equatable {
    case encodingFailed
    case unhandledStatus(OSStatus)
}
