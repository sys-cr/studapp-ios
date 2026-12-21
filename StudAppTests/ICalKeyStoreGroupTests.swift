//
//  ICalKeyStoreGroupTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The non-expiring iCal key lives in an app-only Keychain group, not in
//  the group the app shares with the File Provider extension, which never
//  needs it. A key found in the shared group moves over. Hosted, because only the app carries the
//  Keychain entitlements.
//

import Security
@testable import StudApp
import StudIpPlatform
import XCTest

final class ICalKeyStoreGroupTests: XCTestCase {
    private static let orgId = "ical-group-probe"
    private static let service = "de.studapp2.open.ical.keys"

    override func tearDown() {
        try? ICalKeyStore().delete(forOrgId: Self.orgId)
        super.tearDown()
    }

    func test_save_writesIntoTheAppOnlyGroup() throws {
        let privateGroup = try XCTUnwrap(ICalKeyStore.privateAccessGroup(), "Info.plist lacks the app-only group")
        let sharedGroup = try XCTUnwrap(KeychainTokenStorage.sharedAccessGroup())

        try ICalKeyStore(accessGroup: privateGroup).save("PROBE123", forOrgId: Self.orgId)

        XCTAssertTrue(Self.exists(in: privateGroup))
        XCTAssertFalse(Self.exists(in: sharedGroup), "the File Provider extension can read the shared group")
    }

    func test_legacyKeyInTheSharedGroup_movesOnMigration() throws {
        let privateGroup = try XCTUnwrap(ICalKeyStore.privateAccessGroup())
        let sharedGroup = try XCTUnwrap(KeychainTokenStorage.sharedAccessGroup())
        let legacy: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.orgId,
            kSecAttrAccessGroup as String: sharedGroup,
            kSecValueData as String: Data("LEGACY12".utf8)
        ]
        XCTAssertEqual(SecItemAdd(legacy as CFDictionary, nil), errSecSuccess)
        let store = ICalKeyStore(accessGroup: privateGroup)

        store.migrateToPrivateGroup()

        XCTAssertEqual(store.load(forOrgId: Self.orgId), "LEGACY12", "the key survives the move")
        XCTAssertTrue(Self.exists(in: privateGroup))
        XCTAssertFalse(Self.exists(in: sharedGroup))
    }

    private static func exists(in group: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: self.service,
            kSecAttrAccount as String: self.orgId,
            kSecAttrAccessGroup as String: group
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }
}
