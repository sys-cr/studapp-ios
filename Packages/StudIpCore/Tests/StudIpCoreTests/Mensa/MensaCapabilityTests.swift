//
//  MensaCapabilityTests.swift
//  StudIpCoreTests / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The registry gate of the mensa and which failures may fall back to an
//  outdated cached menu.
//

@testable import StudIpCore
import XCTest

final class MensaCapabilityTests: StudIpTestCase {
    func test_mensa_requiresTheRegistryFeature() {
        XCTAssertFalse(MensaCapability.isEnabled(for: BlubberFixtures.organization()))
        XCTAssertFalse(MensaCapability.isEnabled(for: BlubberFixtures.organization(features: ["courses", "blubber"])))
        XCTAssertTrue(MensaCapability.isEnabled(for: BlubberFixtures.organization(features: ["courses", "mensa"])))
    }

    func test_staleFallback_onlyForUnreachableOverloadedOrGarbage() {
        XCTAssertTrue(MensaError.transport.allowsStaleFallback)
        XCTAssertTrue(MensaError.malformedResponse.allowsStaleFallback)
        XCTAssertTrue(MensaError.http(status: 429).allowsStaleFallback)
        XCTAssertTrue(MensaError.http(status: 500).allowsStaleFallback)
        XCTAssertTrue(MensaError.http(status: 599).allowsStaleFallback)
        for status in [400, 401, 403, 404, 410, 428, 430, 499, 600] {
            XCTAssertFalse(MensaError.http(status: status).allowsStaleFallback, "\(status)")
        }
    }
}
