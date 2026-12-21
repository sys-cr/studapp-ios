//
//  AuthErrorScrubTests.swift
//  StudIpPlatformTests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for `AuthError.scrubbedBody` – ensures token-like values are
//  redacted from a token-endpoint response body before it is carried in
//  `authorizationFailed`.
//

@testable import StudIpPlatform
import XCTest

final class AuthErrorScrubTests: XCTestCase {
    /// JSON token fields are redacted, non-sensitive fields preserved.
    func test_scrub_redactsJsonTokenFields() {
        let raw = #"{"error":"invalid_grant","access_token":"abc.def.ghi","refresh_token":"r-secret"}"#
        let scrubbed = AuthError.scrubbedBody(raw) ?? ""
        XCTAssertFalse(scrubbed.contains("abc.def.ghi"))
        XCTAssertFalse(scrubbed.contains("r-secret"))
        XCTAssertTrue(scrubbed.contains("invalid_grant"))
        XCTAssertTrue(scrubbed.contains("<redacted>"))
    }

    /// Form-encoded token values are redacted too.
    func test_scrub_redactsFormEncodedTokens() {
        let raw = "error=invalid_grant&id_token=jwt.value.here&code=authcode123"
        let scrubbed = AuthError.scrubbedBody(raw) ?? ""
        XCTAssertFalse(scrubbed.contains("jwt.value.here"))
        XCTAssertFalse(scrubbed.contains("authcode123"))
        XCTAssertTrue(scrubbed.contains("error=invalid_grant"))
    }

    /// The body is capped to a bounded length.
    func test_scrub_capsLength() {
        let raw = String(repeating: "x", count: 4_000)
        let scrubbed = AuthError.scrubbedBody(raw) ?? ""
        XCTAssertLessThanOrEqual(scrubbed.count, 512)
    }

    /// `nil` and empty pass through unchanged.
    func test_scrub_passesThroughNilAndEmpty() {
        XCTAssertNil(AuthError.scrubbedBody(nil))
        XCTAssertEqual(AuthError.scrubbedBody(""), "")
    }
}
