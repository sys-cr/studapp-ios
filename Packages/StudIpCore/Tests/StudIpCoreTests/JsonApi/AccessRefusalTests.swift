//
//  AccessRefusalTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The reason the plugin's token endpoint names for a refused person. An
//  unknown or missing code must read as no reason at all.
//

@testable import StudIpCore
import XCTest

final class AccessRefusalTests: StudIpTestCase {
    func test_tokenError_namesTheRefusal_onlyWithAKnownCode() {
        func refusal(_ body: String) -> AccessRefusal? {
            AccessRefusal(tokenErrorBody: Data(body.utf8))
        }
        XCTAssertEqual(
            refusal(#"{"error":"invalid_request","app_connect_code":"app-connect-access-blocked"}"#), .blocked
        )
        XCTAssertEqual(
            refusal(#"{"error":"invalid_grant","app_connect_code":"app-connect-access-privileged"}"#), .privileged
        )
        for body in [
            #"{"error":"invalid_grant"}"#, #"{"app_connect_code":"app-connect-something-new"}"#,
            #"{"app_connect_code":7}"#, "<html>app-connect-access-blocked</html>", ""
        ] {
            XCTAssertNil(refusal(body), body)
        }
    }
}
