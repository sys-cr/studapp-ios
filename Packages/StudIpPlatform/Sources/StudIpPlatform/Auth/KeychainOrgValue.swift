//
//  KeychainOrgValue.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  One short text per site in the Keychain: account = site id, readable
//  after the first unlock, never synced.
//

import Foundation
import Security

/// The Keychain items of one service. Callers serialise access.
struct KeychainOrgValue {
    let service: String
    /// The app-private group in production; `nil` keeps the process's
    /// default group.
    let accessGroup: String?

    /// The stored text, from any group the app can read, so a value written
    /// without the group is found again.
    func load(_ orgId: String) -> String? {
        var query = self.query(orgId)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Adds a new item; fails when the site already has one. A build without
    /// the entitlement for the group falls back to the default group.
    func add(_ value: String, for orgId: String) throws {
        var item = self.query(orgId)
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        item[kSecAttrAccessGroup as String] = self.accessGroup
        var status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecMissingEntitlement, self.accessGroup != nil {
            item[kSecAttrAccessGroup as String] = nil
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw DeviceIdStoreError.unhandledStatus(status) }
    }

    /// Removes the item from every group the app can write to.
    func delete(_ orgId: String) throws {
        let status = SecItemDelete(self.query(orgId) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw DeviceIdStoreError.unhandledStatus(status)
        }
    }

    private func query(_ orgId: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: self.service,
            kSecAttrAccount as String: orgId
        ]
    }
}
