//
//  KeychainTokenStorageTests.swift
//  StudIpPlatformTests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for `KeychainTokenStorage`.
//
//  Exercises the real keychain implementation – works on macOS
//  (test runner) and iOS simulator. Each test clears the test org at the
//  start and end so tests run order-independently.
//
//  Constraints:
//     – Service = OrgID, Account = sub claim,
//                 kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
//     – Tenant isolation via OrgID
//

import Security
@testable import StudIpPlatform
import XCTest

final class KeychainTokenStorageTests: XCTestCase {
    private let testOrgId = "studapp-test-org-keychain-suite"
    private let otherOrgId = "studapp-test-org-keychain-other"
    private let testSubClaim = "user-test-12345"

    private var storage: KeychainTokenStorage!

    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipIf(
            Self.keychainUnavailable,
            "Unhosted test bundle has no keychain entitlement (errSecMissingEntitlement); run hosted or on macOS"
        )
        self.storage = KeychainTokenStorage()
        // Reset to a clean state
        try? await self.storage.deleteTokens(for: self.testOrgId)
        try? await self.storage.deleteTokens(for: self.otherOrgId)
    }

    override func tearDown() async throws {
        if let storage = self.storage {
            try? await storage.deleteTokens(for: self.testOrgId)
            try? await storage.deleteTokens(for: self.otherOrgId)
        }
        try await super.tearDown()
    }

    // MARK: - Save + load roundtrip

    /// Saved tokens load back identical.
    func test_keychain_saveAndLoadRoundtrip() async throws {
        let tokens = OAuth2Tokens(
            accessToken: "test_access_value",
            refreshToken: "test_refresh_value",
            expiresAt: Date(timeIntervalSince1970: 1_900_000_000),
            scope: ["openid", "profile"],
            sub: testSubClaim
        )

        try await storage.saveTokens(tokens, for: self.testOrgId)
        let loaded = try await storage.loadTokens(for: self.testOrgId)

        XCTAssertEqual(loaded, tokens)
    }

    /// Loading without a prior save returns nil (no crash).
    func test_keychain_loadReturnsNilWhenNothingSaved() async throws {
        let loaded = try await storage.loadTokens(for: self.testOrgId)
        XCTAssertNil(loaded)
    }

    // MARK: - Update (second save overwrites)

    /// Repeated `saveTokens` for the same org overwrites the previous entry.
    func test_keychain_secondSaveOverwritesFirst() async throws {
        let first = OAuth2Tokens(
            accessToken: "first_access",
            refreshToken: "first_refresh",
            expiresAt: Date(timeIntervalSince1970: 1_800_000_000),
            scope: ["openid"],
            sub: testSubClaim
        )
        let second = OAuth2Tokens(
            accessToken: "second_access",
            refreshToken: "second_refresh",
            expiresAt: Date(timeIntervalSince1970: 1_900_000_000),
            scope: ["openid", "profile"],
            sub: testSubClaim
        )

        try await storage.saveTokens(first, for: self.testOrgId)
        try await self.storage.saveTokens(second, for: self.testOrgId)

        let loaded = try await storage.loadTokens(for: self.testOrgId)
        XCTAssertEqual(loaded, second, "Second save must overwrite the first entry")
    }

    // MARK: - Delete

    /// After `deleteTokens`, `loadTokens` returns nil.
    func test_keychain_deleteRemovesTokens() async throws {
        let tokens = OAuth2Tokens(
            accessToken: "AT", refreshToken: "RT",
            expiresAt: Date(timeIntervalSinceNow: 3_600),
            scope: ["openid"], sub: testSubClaim
        )

        try await storage.saveTokens(tokens, for: self.testOrgId)
        try await self.storage.deleteTokens(for: self.testOrgId)

        let loaded = try await storage.loadTokens(for: self.testOrgId)
        XCTAssertNil(loaded, "After delete, no tokens must remain")
    }

    /// `deleteTokens` for an org without an entry does not throw.
    func test_keychain_deleteIsIdempotent() async throws {
        // First delete – nothing there
        try await self.storage.deleteTokens(for: self.testOrgId)
        // Second delete – still nothing there
        try await self.storage.deleteTokens(for: self.testOrgId)
        // no throw
    }

    // MARK: - Tenant isolation

    /// Tokens for org A are not readable from org B – different service names
    /// in the keychain provide isolation.
    func test_keychain_tenantIsolationBetweenOrgs() async throws {
        let tokensForA = OAuth2Tokens(
            accessToken: "A_access", refreshToken: "A_refresh",
            expiresAt: Date(timeIntervalSinceNow: 3_600),
            scope: ["openid"], sub: "user-A"
        )
        let tokensForB = OAuth2Tokens(
            accessToken: "B_access", refreshToken: "B_refresh",
            expiresAt: Date(timeIntervalSinceNow: 3_600),
            scope: ["openid"], sub: "user-B"
        )

        try await storage.saveTokens(tokensForA, for: self.testOrgId)
        try await self.storage.saveTokens(tokensForB, for: self.otherOrgId)

        let loadedA = try await storage.loadTokens(for: self.testOrgId)
        let loadedB = try await storage.loadTokens(for: self.otherOrgId)

        XCTAssertEqual(loadedA?.accessToken, "A_access")
        XCTAssertEqual(loadedB?.accessToken, "B_access")
        XCTAssertNotEqual(loadedA, loadedB)
    }

    /// Deleting for org A does not affect tokens of org B.
    func test_keychain_deleteOnlyAffectsSpecifiedOrg() async throws {
        let tokens = OAuth2Tokens(
            accessToken: "AT", refreshToken: "RT",
            expiresAt: Date(timeIntervalSinceNow: 3_600),
            scope: ["openid"], sub: testSubClaim
        )

        try await storage.saveTokens(tokens, for: self.testOrgId)
        try await self.storage.saveTokens(tokens, for: self.otherOrgId)

        try await self.storage.deleteTokens(for: self.testOrgId)

        let loadedAfterDeleteTest = try await storage.loadTokens(for: self.testOrgId)
        let loadedAfterDeleteOther = try await storage.loadTokens(for: self.otherOrgId)
        XCTAssertNil(loadedAfterDeleteTest)
        XCTAssertNotNil(
            loadedAfterDeleteOther,
            "Tokens for otherOrgId must not be deleted alongside"
        )
    }

    // MARK: - One item per org

    /// A second sign-in to the same org with a *different* account must
    /// replace the stored item rather than add a sibling under the same
    /// service: `loadTokens` matches the service alone, so two items would
    /// make the loaded token undefined (the reinstall scenario).
    func test_keychain_saveReplacesItemsOfOtherAccountsInSameOrg() async throws {
        let first = OAuth2Tokens(
            accessToken: "first_access", refreshToken: "first_refresh",
            expiresAt: Date(timeIntervalSinceNow: 3_600),
            scope: ["openid"], sub: "user-first"
        )
        let second = OAuth2Tokens(
            accessToken: "second_access", refreshToken: "second_refresh",
            expiresAt: Date(timeIntervalSinceNow: 3_600),
            scope: ["openid"], sub: "user-second"
        )

        try await storage.saveTokens(first, for: self.testOrgId)
        try await self.storage.saveTokens(second, for: self.testOrgId)

        XCTAssertEqual(self.keychainItemCount(forOrgId: self.testOrgId), 1)
        let loaded = try await storage.loadTokens(for: self.testOrgId)
        XCTAssertEqual(loaded, second, "The most recent sign-in must win")
    }

    /// A refresh rewrites the item in place. Delete-then-add left a
    /// moment without tokens in which the File Provider extension saw the
    /// user as signed out; the persistent reference of an updated item stays
    /// the same, a re-added one gets a new one.
    func test_keychain_secondSave_updatesTheItemInPlace() async throws {
        let first = OAuth2Tokens(
            accessToken: "first_access", refreshToken: "first_refresh",
            expiresAt: Date(timeIntervalSinceNow: 3_600), scope: ["openid"], sub: testSubClaim
        )
        let refreshed = OAuth2Tokens(
            accessToken: "refreshed_access", refreshToken: "refreshed_refresh",
            expiresAt: Date(timeIntervalSinceNow: 7_200), scope: ["openid"], sub: testSubClaim
        )

        try await self.storage.saveTokens(first, for: self.testOrgId)
        let before = try XCTUnwrap(self.persistentReference(forOrgId: self.testOrgId))
        try await self.storage.saveTokens(refreshed, for: self.testOrgId)
        let after = try XCTUnwrap(self.persistentReference(forOrgId: self.testOrgId))

        XCTAssertEqual(before, after, "the item must be updated, not deleted and added again")
        let loaded = try await self.storage.loadTokens(for: self.testOrgId)
        XCTAssertEqual(loaded, refreshed)
    }

    /// Two items under one service (an older build across a reinstall)
    /// collapse into one on the next save.
    func test_keychain_save_collapsesLegacyDuplicates() async throws {
        for account in ["legacy-a", "legacy-b"] {
            let add: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "de.studapp2.open.tokens." + self.testOrgId,
                kSecAttrAccount as String: account,
                kSecValueData as String: Data("{}".utf8)
            ]
            XCTAssertEqual(SecItemAdd(add as CFDictionary, nil), errSecSuccess)
        }
        let tokens = OAuth2Tokens(
            accessToken: "AT", refreshToken: "RT",
            expiresAt: Date(timeIntervalSinceNow: 3_600), scope: ["openid"], sub: testSubClaim
        )

        try await self.storage.saveTokens(tokens, for: self.testOrgId)

        XCTAssertEqual(self.keychainItemCount(forOrgId: self.testOrgId), 1)
        let loaded = try await self.storage.loadTokens(for: self.testOrgId)
        XCTAssertEqual(loaded, tokens)
    }

    private func persistentReference(forOrgId orgId: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "de.studapp2.open.tokens." + orgId,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnPersistentRef as String: true
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    /// Number of generic-password items stored under the org's service name.
    private func keychainItemCount(forOrgId orgId: String) -> Int {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "de.studapp2.open.tokens." + orgId,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: true
        ]
        var items: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &items)
        guard status == errSecSuccess else { return 0 }
        return (items as? [[String: Any]])?.count ?? 0
    }

    /// Probes the keychain once: an unhosted simulator test bundle is refused
    /// with `errSecMissingEntitlement`, which says nothing about the code.
    private static let keychainUnavailable: Bool = {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "de.studapp2.open.tokens.keychain-probe",
            kSecAttrAccount as String: "probe",
            kSecValueData as String: Data([0])
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        SecItemDelete(query as CFDictionary)
        return status == errSecMissingEntitlement
    }()
}
