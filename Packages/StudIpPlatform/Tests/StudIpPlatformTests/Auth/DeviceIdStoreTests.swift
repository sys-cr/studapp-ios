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
}
