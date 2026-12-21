//
//  CalendarSubscribeURLTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import XCTest

@MainActor
final class CalendarSubscribeURLTests: XCTestCase {
    private let key = "AbCd1234"

    private func webcal(_ root: String) -> URL? {
        CalendarSubscribeViewModel.makeWebcalURL(siteRoot: URL(string: root)!, key: self.key)
    }

    func test_httpsWithoutPort_buildsWebcalURL() {
        XCTAssertEqual(
            self.webcal("https://studip.example/")?.absoluteString,
            "webcal://studip.example/dispatch.php/ical/index/AbCd1234"
        )
    }

    func test_httpsWithDefaultPort_dropsThePort() {
        XCTAssertEqual(
            self.webcal("https://studip.example:443/")?.absoluteString,
            "webcal://studip.example/dispatch.php/ical/index/AbCd1234"
        )
    }

    func test_siteBelowAPath_keepsThePath() {
        XCTAssertEqual(
            self.webcal("https://studip.example/studip/")?.absoluteString,
            "webcal://studip.example/studip/dispatch.php/ical/index/AbCd1234"
        )
    }

    func test_nonDefaultPort_refusesToBuild() {
        XCTAssertNil(self.webcal("https://studip.example:8443/"))
        XCTAssertNil(self.webcal("https://studip.example:80/"))
    }

    func test_nonHttpsScheme_refusesToBuild() {
        XCTAssertNil(self.webcal("http://studip.example/"))
        XCTAssertNil(self.webcal("ftp://studip.example/"))
    }

    func test_invalidKey_refusesToBuild() throws {
        XCTAssertNil(
            try CalendarSubscribeViewModel.makeWebcalURL(
                siteRoot: XCTUnwrap(URL(string: "https://studip.example/")),
                key: "short"
            )
        )
    }

    func test_keysFromTheCoreAndThePluginAreBothValid() {
        XCTAssertTrue(CalendarSubscribeViewModel.isValidKey("AbCd1234"))
        XCTAssertTrue(CalendarSubscribeViewModel.isValidKey("abc123"))
        XCTAssertTrue(CalendarSubscribeViewModel.isValidKey("k3v9q0x7m2c8w1z5r6t4y8u0i2o3p9a1"))
        XCTAssertFalse(CalendarSubscribeViewModel.isValidKey("abc12"))
        XCTAssertFalse(CalendarSubscribeViewModel.isValidKey("k3v9q0x7m2c8w1z5r6t4y8u0i2o3p9a1b"))
        XCTAssertFalse(CalendarSubscribeViewModel.isValidKey("abcdefgä"))
    }

    func test_aPluginKeyBuildsTheWebcalURL() throws {
        XCTAssertEqual(
            try CalendarSubscribeViewModel.makeWebcalURL(
                siteRoot: XCTUnwrap(URL(string: "https://studip.example/")),
                key: "k3v9q0x7m2c8w1z5r6t4y8u0i2o3p9a1" // gitleaks:allow (made-up test key)
            )?.absoluteString,
            "webcal://studip.example/dispatch.php/ical/index/k3v9q0x7m2c8w1z5r6t4y8u0i2o3p9a1"
        )
    }

    // MARK: - Profile page

    func test_profileURL_isBuiltBelowTheInstallationRoot() throws {
        XCTAssertEqual(
            try CalendarSubscribeViewModel.makeProfileURL(
                jsonApiBaseUrl: XCTUnwrap(URL(string: "https://studip.example/jsonapi.php/v1/"))
            )?.absoluteString,
            "https://studip.example/dispatch.php/calendar/calendar/publish"
        )
        XCTAssertEqual(
            try CalendarSubscribeViewModel.makeProfileURL(
                jsonApiBaseUrl: XCTUnwrap(URL(string: "https://studip.example/studip/jsonapi.php/v1/"))
            )?.absoluteString,
            "https://studip.example/studip/dispatch.php/calendar/calendar/publish"
        )
    }
}
