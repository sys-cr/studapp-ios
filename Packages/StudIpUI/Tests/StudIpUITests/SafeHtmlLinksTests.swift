//
//  SafeHtmlLinksTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpUI
import XCTest

final class SafeHtmlLinksTests: XCTestCase {
    func test_webAndMailLinksOpen_everythingElseIsDropped() throws {
        for link in ["https://example.org/a", "HTTP://example.org", "mailto:info@example.org"] {
            XCTAssertTrue(try SafeHtmlLinks.isOpened(XCTUnwrap(URL(string: link))), link)
        }
        for link in ["tel:110", "sms:110", "other-app://open", "file:///etc/hosts", "/relative"] {
            XCTAssertFalse(try SafeHtmlLinks.isOpened(XCTUnwrap(URL(string: link))), link)
        }
    }
}
