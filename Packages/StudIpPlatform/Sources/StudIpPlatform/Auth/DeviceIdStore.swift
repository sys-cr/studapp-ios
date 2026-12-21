//
//  DeviceIdStore.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The random device id the app sends to a site when it connects. One id
//  per site, so two sites cannot link the device; discarded at sign-out,
//  so no identifier outlives the account it was used with – connecting
//  again is a new device.
//

import Foundation
import Security

/// Source of the per-site device id.
public protocol DeviceIdStore: Sendable {
    /// The id for `orgId`, created on first use.
    func deviceId(for orgId: String) throws -> String

    /// Forgets the id of `orgId`; the next connection gets a new one.
    func deleteDeviceId(for orgId: String) throws
}

/// Keychain-backed ``DeviceIdStore``: service `de.studapp2.open.device-id`,
/// account = site id, readable after the first unlock, never synced.
public final class KeychainDeviceIdStore: DeviceIdStore, @unchecked Sendable {
    private static let service = "de.studapp2.open.device-id"
    private let accessGroup: String?
    private let lock = NSLock()

    /// - Parameter accessGroup: the app-private group in production; `nil`
    ///   keeps the process's default group.
    public init(accessGroup: String? = nil) {
        self.accessGroup = accessGroup
    }

    /// Reads the site's id, or creates and stores a new random one.
    public func deviceId(for orgId: String) throws -> String {
        self.lock.lock()
        defer { self.lock.unlock() }
        if let existing = self.load(orgId) { return existing }
        let created = UUID().uuidString.lowercased()
        var item = self.query(orgId)
        item[kSecValueData as String] = Data(created.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        var status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecMissingEntitlement, self.accessGroup != nil {
            item[kSecAttrAccessGroup as String] = nil
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw DeviceIdStoreError.unhandledStatus(status) }
        return created
    }

    /// Removes the site's id from every group the app can write to.
    public func deleteDeviceId(for orgId: String) throws {
        self.lock.lock()
        defer { self.lock.unlock() }
        var query = self.query(orgId)
        query[kSecAttrAccessGroup as String] = nil
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw DeviceIdStoreError.unhandledStatus(status)
        }
    }

    private func load(_ orgId: String) -> String? {
        var query = self.query(orgId)
        // Any group the app can read, so a fallback write is found again.
        query[kSecAttrAccessGroup as String] = nil
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8),
              UUID(uuidString: value) != nil
        else { return nil }
        return value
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

/// Errors of ``KeychainDeviceIdStore``.
public enum DeviceIdStoreError: Error, Equatable, Sendable {
    case unhandledStatus(OSStatus)
}

/// ``DeviceIdStore`` in memory, for previews, UI tests and unit tests.
public final class InMemoryDeviceIdStore: DeviceIdStore, @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [String: String] = [:]

    /// Creates an empty store.
    public init() {}

    /// The id for `orgId`, created on first use.
    public func deviceId(for orgId: String) throws -> String {
        self.lock.lock()
        defer { self.lock.unlock() }
        if let id = self.ids[orgId] { return id }
        let id = UUID().uuidString.lowercased()
        self.ids[orgId] = id
        return id
    }

    /// Forgets the id of `orgId`.
    public func deleteDeviceId(for orgId: String) throws {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.ids[orgId] = nil
    }
}
