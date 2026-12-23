//
//  AppAttestKeyStore.swift
//  StudIpPlatform / Auth / AppAttest
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The id of the App Attest key a site knows, one per site: the key itself
//  stays in the Secure Enclave. Discarded at sign-out with the device id,
//  so connecting again attests a new key.
//

import Foundation
import Security

/// Where the app keeps the id of each site's attested key.
public protocol AppAttestKeyStore: Sendable {
    /// The key id for `orgId`, `nil` when the site has none.
    func keyId(for orgId: String) -> String?
    /// Remembers the key id the site was sent.
    func save(_ keyId: String, for orgId: String) throws
    /// Forgets the key id of `orgId`.
    func deleteKeyId(for orgId: String) throws
}

/// Keychain-backed ``AppAttestKeyStore``: service
/// `de.studapp2.open.app-attest`, account = site id, readable after the
/// first unlock, never synced.
public final class KeychainAppAttestKeyStore: AppAttestKeyStore, @unchecked Sendable {
    static let service = "de.studapp2.open.app-attest"
    private let accessGroup: String?
    private let lock = NSLock()

    /// - Parameter accessGroup: the app-private group in production; `nil`
    ///   keeps the process's default group.
    public init(accessGroup: String? = nil) {
        self.accessGroup = accessGroup
    }

    /// The stored key id of the site.
    public func keyId(for orgId: String) -> String? {
        self.lock.lock()
        defer { self.lock.unlock() }
        var query = self.query(orgId)
        query[kSecAttrAccessGroup as String] = nil
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8), value.isEmpty == false
        else { return nil }
        return value
    }

    /// Replaces the stored key id of the site.
    public func save(_ keyId: String, for orgId: String) throws {
        self.lock.lock()
        defer { self.lock.unlock() }
        var delete = self.query(orgId)
        delete[kSecAttrAccessGroup as String] = nil
        SecItemDelete(delete as CFDictionary)
        var item = self.query(orgId)
        item[kSecValueData as String] = Data(keyId.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        var status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecMissingEntitlement, self.accessGroup != nil {
            item[kSecAttrAccessGroup as String] = nil
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw DeviceIdStoreError.unhandledStatus(status) }
    }

    /// Removes the site's key id from every group the app can write to.
    public func deleteKeyId(for orgId: String) throws {
        self.lock.lock()
        defer { self.lock.unlock() }
        var query = self.query(orgId)
        query[kSecAttrAccessGroup as String] = nil
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw DeviceIdStoreError.unhandledStatus(status)
        }
    }

    private func query(_ orgId: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: orgId
        ]
        if let accessGroup = self.accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }
}

/// ``AppAttestKeyStore`` in memory, for previews, UI tests and unit tests.
public final class InMemoryAppAttestKeyStore: AppAttestKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [String: String] = [:]

    /// Creates an empty store.
    public init() {}

    /// The key id of `orgId`.
    public func keyId(for orgId: String) -> String? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.ids[orgId]
    }

    /// Remembers the key id.
    public func save(_ keyId: String, for orgId: String) throws {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.ids[orgId] = keyId
    }

    /// Forgets the key id.
    public func deleteKeyId(for orgId: String) throws {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.ids[orgId] = nil
    }
}
