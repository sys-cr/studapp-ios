//
//  SupportEmailSanitizerTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore
import XCTest

final class SupportEmailSanitizerTests: StudIpTestCase {
    func testAcceptsPlainInstitutionAddresses() {
        XCTAssertEqual(
            SupportEmailSanitizer.sanitized("elearning@uni-nord.example"),
            "elearning@uni-nord.example"
        )
        XCTAssertEqual(
            SupportEmailSanitizer.sanitized("  studip-support@rz.tu-sued.example  "),
            "studip-support@rz.tu-sued.example"
        )
    }

    func testRejectsAbsentOrEmptyAddresses() {
        XCTAssertNil(SupportEmailSanitizer.sanitized(nil))
        XCTAssertNil(SupportEmailSanitizer.sanitized(""))
        XCTAssertNil(SupportEmailSanitizer.sanitized("   "))
    }

    /// A record whose address smuggles URL structure must be dropped whole:
    /// escaped, it would still open a composer addressed somewhere else.
    func testRejectsMailtoHeaderInjection() {
        XCTAssertNil(SupportEmailSanitizer.sanitized("help@uni.de?bcc=attacker@evil.example"))
        XCTAssertNil(SupportEmailSanitizer.sanitized("help@uni.de&subject=Passwort"))
        XCTAssertNil(SupportEmailSanitizer.sanitized("help@uni.de,attacker@evil.example"))
        XCTAssertNil(SupportEmailSanitizer.sanitized("help@uni.de\nbcc:attacker@evil.example"))
        XCTAssertNil(SupportEmailSanitizer.sanitized("\"Support\" <help@uni.de>"))
    }

    func testRejectsMalformedAddresses() {
        XCTAssertNil(SupportEmailSanitizer.sanitized("uni-nord.example"))
        XCTAssertNil(SupportEmailSanitizer.sanitized("@uni-nord.example"))
        XCTAssertNil(SupportEmailSanitizer.sanitized("help@"))
        XCTAssertNil(SupportEmailSanitizer.sanitized("help@localhost"))
        XCTAssertNil(SupportEmailSanitizer.sanitized("help@uni."))
        XCTAssertNil(SupportEmailSanitizer.sanitized("help@uni.d"))
        XCTAssertNil(SupportEmailSanitizer.sanitized("a@b@uni-nord.example"))
        XCTAssertNil(SupportEmailSanitizer.sanitized(String(repeating: "a", count: 250) + "@uni.de"))
    }
}
