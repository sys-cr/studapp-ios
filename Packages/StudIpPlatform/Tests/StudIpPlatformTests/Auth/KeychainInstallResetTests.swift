//
//  KeychainInstallResetTests.swift
//  StudIpPlatformTests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The first launch of an install clears the Keychain items a previous
//  install left, once, and never while a stored session still owns them.
//

import Security
@testable import StudIpPlatform
import XCTest

final class KeychainInstallResetTests: XCTestCase {
    private let suiteName = "keychain-install-reset-tests"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        self.defaults = UserDefaults(suiteName: self.suiteName)
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }

    override func tearDown() {
        self.defaults.removePersistentDomain(forName: self.suiteName)
        super.tearDown()
    }

    // MARK: - Decision

    func test_freshInstallWithoutSession_clearsOnce() {
        var clears = 0
        XCTAssertTrue(KeychainInstallReset.runOnce(defaults: self.defaults, hasStoredSession: false) { clears += 1 })
        XCTAssertFalse(KeychainInstallReset.runOnce(defaults: self.defaults, hasStoredSession: false) { clears += 1 })
        XCTAssertEqual(clears, 1)
    }

    /// An update of a build without the marker keeps the signed-in account.
    func test_updateWithStoredSession_keepsTheItems_andSetsTheMarker() {
        var clears = 0
        XCTAssertFalse(KeychainInstallReset.runOnce(defaults: self.defaults, hasStoredSession: true) { clears += 1 })
        XCTAssertEqual(clears, 0)
        XCTAssertTrue(self.defaults.bool(forKey: KeychainInstallReset.markerKey))
    }

    // MARK: - Keychain

    func test_deleteItems_removesMatchingServicesOnly() async throws {
        try XCTSkipIf(Self.keychainUnavailable, "Unhosted test bundle has no keychain entitlement")
        let storage = KeychainTokenStorage()
        let orgId = "install-reset-test-org"
        let tokens = OAuth2Tokens(
            accessToken: "test_access_value",
            refreshToken: "test_refresh_value",
            expiresAt: Date(timeIntervalSince1970: 1_900_000_000),
            scope: [],
            sub: "install-reset-user"
        )
        let otherOrgId = "install-reset-other-org"
        try await storage.saveTokens(tokens, for: orgId)
        try await storage.saveTokens(tokens, for: otherOrgId)

        let removed = KeychainInstallReset.deleteItems(servicePrefix: "de.studapp2.open.tokens.\(orgId)")

        XCTAssertEqual(removed, 1)
        let afterReset = try await storage.loadTokens(for: orgId)
        XCTAssertNil(afterReset)
        let kept = try await storage.loadTokens(for: otherOrgId)
        XCTAssertNotNil(kept, "a service outside the prefix stays")
        try await storage.deleteTokens(for: otherOrgId)
    }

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
