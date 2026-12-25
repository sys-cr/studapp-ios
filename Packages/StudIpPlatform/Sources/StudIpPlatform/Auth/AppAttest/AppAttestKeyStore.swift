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
    private let item: KeychainOrgValue
    private let lock = NSLock()

    /// - Parameter accessGroup: the app-private group in production; `nil`
    ///   keeps the process's default group.
    public init(accessGroup: String? = nil) {
        self.item = KeychainOrgValue(service: Self.service, accessGroup: accessGroup)
    }

    /// The stored key id of the site.
    public func keyId(for orgId: String) -> String? {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let value = self.item.load(orgId), value.isEmpty == false else { return nil }
        return value
    }

    /// Replaces the stored key id of the site.
    public func save(_ keyId: String, for orgId: String) throws {
        self.lock.lock()
        defer { self.lock.unlock() }
        try? self.item.delete(orgId)
        try self.item.add(keyId, for: orgId)
    }

    /// Removes the site's key id from every group the app can write to.
    public func deleteKeyId(for orgId: String) throws {
        self.lock.lock()
        defer { self.lock.unlock() }
        try self.item.delete(orgId)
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
