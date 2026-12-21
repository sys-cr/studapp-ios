//
//  DevServerConfigTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The local test instance comes from the developer's environment and is
//  remembered; nothing about it is compiled in. Its OAuth client is only
//  a fallback for an instance without app-connect.
//

@testable import StudApp
import StudIpCore
import XCTest

final class DevServerConfigTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        self.suiteName = "DevServerConfigTests.\(UUID().uuidString)"
        self.defaults = UserDefaults(suiteName: self.suiteName)
    }

    override func tearDown() {
        self.defaults.removePersistentDomain(forName: self.suiteName)
        super.tearDown()
    }

    func test_environmentDefinesTheServer() throws {
        let server = try XCTUnwrap(DevServerConfig.resolve(
            environment: ["STUDIP_BASE_URL_DEV": "http://localhost:9123", "OAUTH2_CLIENT_ID_DEV": "7"],
            defaults: self.defaults
        ))
        XCTAssertEqual(server.address.authority, "localhost:9123")
        XCTAssertEqual(server.fallbackClientId, "7")
    }

    func test_lastValuesAreRememberedForLaunchesWithoutXcode() {
        _ = DevServerConfig.resolve(
            environment: ["STUDIP_BASE_URL_DEV": "http://localhost:9123", "OAUTH2_CLIENT_ID_DEV": "7"],
            defaults: self.defaults
        )
        let server = DevServerConfig.resolve(environment: [:], defaults: self.defaults)
        XCTAssertEqual(server?.address.authority, "localhost:9123")
    }

    func test_theClientIsOptional() throws {
        XCTAssertNil(DevServerConfig.resolve(environment: [:], defaults: self.defaults))
        let server = try XCTUnwrap(DevServerConfig.resolve(
            environment: ["STUDIP_BASE_URL_DEV": "http://localhost:9123"],
            defaults: self.defaults
        ))
        XCTAssertNil(server.fallbackClientId)
        XCTAssertNil(server.fallbackOrganization())
    }

    func test_instanceBelowAPath_keepsItsBasePath() throws {
        let server = try XCTUnwrap(DevServerConfig.resolve(
            environment: [
                "STUDIP_BASE_URL_DEV": "https://studip-test.example.org/studip/",
                "OAUTH2_CLIENT_ID_DEV": "7"
            ],
            defaults: self.defaults
        ))
        XCTAssertEqual(server.address.id, "studip-test.example.org/studip")
        let organization = try XCTUnwrap(server.fallbackOrganization())
        XCTAssertEqual(organization.id, "studip-test.example.org/studip")
        XCTAssertEqual(
            organization.jsonApiBaseUrl.absoluteString,
            "https://studip-test.example.org/studip/jsonapi.php/v1/"
        )
        XCTAssertEqual(organization.studIpWebUrl?.absoluteString, "https://studip-test.example.org/studip/")
    }

    func test_invalidAddressIsIgnored() {
        for base in [
            "localhost:9123",
            "https://studip-test.example.org/studip/../other",
            "https://studip-test.example.org/stud%20ip",
            "https://studip-test.example.org/studip?x=1",
            "https://studip-test.example.org:8443"
        ] {
            XCTAssertNil(DevServerConfig.resolve(
                environment: ["STUDIP_BASE_URL_DEV": base, "OAUTH2_CLIENT_ID_DEV": "7"],
                defaults: self.defaults
            ), base)
        }
    }

    func test_plainHttpIsOnlyAcceptedForLoopback() {
        XCTAssertNil(DevServerConfig.resolve(
            environment: ["STUDIP_BASE_URL_DEV": "http://192.168.1.42:8062", "OAUTH2_CLIENT_ID_DEV": "7"],
            defaults: self.defaults
        ))
        XCTAssertNotNil(DevServerConfig.resolve(
            environment: ["STUDIP_BASE_URL_DEV": "http://127.0.0.1:8062", "OAUTH2_CLIENT_ID_DEV": "7"],
            defaults: self.defaults
        ))
    }

    func test_httpsIsAcceptedForAnyHost() {
        let server = DevServerConfig.resolve(
            environment: ["STUDIP_BASE_URL_DEV": "https://studip-test.example.org", "OAUTH2_CLIENT_ID_DEV": "7"],
            defaults: self.defaults
        )
        XCTAssertEqual(server?.address.host, "studip-test.example.org")
    }

    func test_fallbackOrganization_usesTheCoreEndpoints() throws {
        let server = try XCTUnwrap(DevServerConfig.resolve(
            environment: ["STUDIP_BASE_URL_DEV": "http://localhost:8062", "OAUTH2_CLIENT_ID_DEV": "dev-client"],
            defaults: self.defaults
        ))
        let org = try XCTUnwrap(server.fallbackOrganization())
        XCTAssertEqual(org.id, "localhost:8062")
        XCTAssertEqual(org.oauth2ClientId, "dev-client")
        XCTAssertEqual(org.oauth2TokenUrl.absoluteString, "http://localhost:8062/dispatch.php/api/oauth2/token")
        XCTAssertEqual(org.jsonApiBaseUrl.absoluteString, "http://localhost:8062/jsonapi.php/v1/")
        XCTAssertTrue(OrganizationURLPolicy.hasConsistentEndpoints(org))
    }
}
