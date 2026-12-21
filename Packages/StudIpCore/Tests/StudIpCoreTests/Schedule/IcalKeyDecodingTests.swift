//
//  IcalKeyDecodingTests.swift
//  StudIpCoreTests / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Reading the plugin's answer about the calendar key – and refusing an
//  address that would send the system calendar somewhere else.
//

@testable import StudIpCore
import XCTest

final class IcalKeyDecodingTests: StudIpTestCase {
    private static let site = URL(string: "https://studip.example/jsonapi.php/v1/")!

    func test_theKeyAndTheWebcalAddressAreRead() throws {
        let json = #"""
        {"data":{"key":"XtlMLwYW","subscribeUrl":"webcal://studip.example/dispatch.php/ical/index/XtlMLwYW","active":true}}
        """#

        let subscription = try JsonApiClient.decodeIcalSubscription(from: Data(json.utf8), site: Self.site)

        XCTAssertEqual(subscription.key, "XtlMLwYW")
        XCTAssertEqual(
            subscription.subscribeUrl?.absoluteString,
            "webcal://studip.example/dispatch.php/ical/index/XtlMLwYW"
        )
    }

    func test_aMissingAddressLeavesTheKey() throws {
        // The site cannot be subscribed to over webcal; the key alone is
        // still worth having, because it can be pasted into a calendar.
        let json = #"{"data":{"key":"XtlMLwYW","subscribeUrl":null,"active":true}}"#

        let subscription = try JsonApiClient.decodeIcalSubscription(from: Data(json.utf8), site: Self.site)

        XCTAssertEqual(subscription.key, "XtlMLwYW")
        XCTAssertNil(subscription.subscribeUrl)
    }

    func test_anAddressThatIsNotWebcalIsDropped() throws {
        for address in [
            "https://studip.example/dispatch.php/ical/index/XtlMLwYW",
            "javascript:alert(1)",
            "webcal:///no-host",
            ""
        ] {
            let json = #"{"data":{"key":"XtlMLwYW","subscribeUrl":"\#(address)"}}"#

            let subscription = try JsonApiClient.decodeIcalSubscription(from: Data(json.utf8), site: Self.site)

            XCTAssertNil(subscription.subscribeUrl, address)
            XCTAssertEqual(subscription.key, "XtlMLwYW", address)
        }
    }

    func test_anAddressOnAnotherHostIsDropped() throws {
        // The key is the whole read access to the calendar; an address that
        // names a different site would hand it to that site.
        let json = #"{"data":{"key":"XtlMLwYW","subscribeUrl":"webcal://evil.example/feed"}}"#

        let subscription = try JsonApiClient.decodeIcalSubscription(from: Data(json.utf8), site: Self.site)

        XCTAssertNil(subscription.subscribeUrl)
        XCTAssertEqual(subscription.key, "XtlMLwYW")
    }

    func test_anAddressOnAnotherPortIsDropped() throws {
        for address in ["webcal://studip.example:8443/feed", "webcal://studip.example:80/feed"] {
            let json = #"{"data":{"key":"XtlMLwYW","subscribeUrl":"\#(address)"}}"#

            let subscription = try JsonApiClient.decodeIcalSubscription(from: Data(json.utf8), site: Self.site)

            XCTAssertNil(subscription.subscribeUrl, address)
        }
    }

    func test_theDefaultPortAndTheHostsCaseDoNotMatter() throws {
        for address in ["webcal://studip.example:443/feed", "webcal://STUDIP.Example/feed"] {
            let json = #"{"data":{"key":"XtlMLwYW","subscribeUrl":"\#(address)"}}"#

            let subscription = try JsonApiClient.decodeIcalSubscription(from: Data(json.utf8), site: Self.site)

            XCTAssertEqual(subscription.subscribeUrl?.absoluteString, address)
        }
    }

    func test_anAnswerWithoutKeyIsAnError() {
        for json in [#"{"data":{}}"#, #"{"data":{"key":""}}"#, "[]"] {
            XCTAssertThrowsError(
                try JsonApiClient.decodeIcalSubscription(from: Data(json.utf8), site: Self.site),
                json
            )
        }
    }
}
