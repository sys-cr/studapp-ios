//
//  KeychainDeviceIdStoreTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The device id per site lives in the Keychain and survives new store
//  instances until it is deleted at sign-out; two sites never share one.
//

import StudIpPlatform
import XCTest

final class KeychainDeviceIdStoreTests: XCTestCase {
    func test_idIsStablePerSite_andDiffersBetweenSites() throws {
        let first = "device-id-probe-\(UUID().uuidString.lowercased()).example.org"
        let second = "device-id-probe-\(UUID().uuidString.lowercased()).example.org"
        let id = try KeychainDeviceIdStore().deviceId(for: first)

        XCTAssertNotNil(UUID(uuidString: id))
        XCTAssertEqual(id, id.lowercased())
        XCTAssertEqual(try KeychainDeviceIdStore().deviceId(for: first), id)
        XCTAssertNotEqual(try KeychainDeviceIdStore().deviceId(for: second), id)
        try KeychainDeviceIdStore().deleteDeviceId(for: second)
        try KeychainDeviceIdStore().deleteDeviceId(for: first)
    }

    func test_deletedId_isReplacedByANewOne() throws {
        let site = "device-id-probe-\(UUID().uuidString.lowercased()).example.org"
        let store = KeychainDeviceIdStore()
        let id = try store.deviceId(for: site)
        try store.deleteDeviceId(for: site)
        try store.deleteDeviceId(for: site)
        let next = try store.deviceId(for: site)
        XCTAssertNotEqual(next, id)
        try store.deleteDeviceId(for: site)
    }
}
