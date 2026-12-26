//
//  DeviceIdStoreTests.swift
//  StudIpPlatform / Tests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  One stable random id per site, never shared between sites.
//

@testable import StudIpPlatform
import XCTest

final class DeviceIdStoreTests: XCTestCase {
    func test_inMemory_isStablePerSite_andDiffersBetweenSites() throws {
        let store = InMemoryDeviceIdStore()
        let first = try store.deviceId(for: "a.example.org")
        XCTAssertEqual(try store.deviceId(for: "a.example.org"), first)
        XCTAssertNotEqual(try store.deviceId(for: "b.example.org"), first)
        XCTAssertNotNil(UUID(uuidString: first))
        XCTAssertEqual(first, first.lowercased())
    }

    func test_inMemory_deletedId_isReplacedByANewOne() throws {
        let store = InMemoryDeviceIdStore()
        let first = try store.deviceId(for: "a.example.org")
        try store.deleteDeviceId(for: "a.example.org")
        XCTAssertNotEqual(try store.deviceId(for: "a.example.org"), first)
    }

    /// Something else under the site's name must not block its id for good.
    func test_keychain_replacesAValueThatIsNoId() throws {
        let orgId = "studapp-test-org-device-id"
        let item = KeychainOrgValue(service: "de.studapp2.open.device-id", accessGroup: nil)
        try? item.delete(orgId)
        do {
            try item.add("no id", for: orgId)
        } catch DeviceIdStoreError.unhandledStatus(errSecMissingEntitlement) {
            throw XCTSkip("Unhosted test bundle has no keychain entitlement; run hosted or on macOS")
        }
        defer { try? item.delete(orgId) }
        let store = KeychainDeviceIdStore()

        let created = try store.deviceId(for: orgId)

        XCTAssertNotNil(UUID(uuidString: created))
        XCTAssertEqual(try store.deviceId(for: orgId), created)
    }
}
