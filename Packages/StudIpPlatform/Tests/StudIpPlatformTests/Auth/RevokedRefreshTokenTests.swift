//
//  RevokedRefreshTokenTests.swift
//  StudIpPlatform / Tests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Once a device is removed in Stud.IP, the app-connect token endpoint
//  answers its refresh with league/oauth2-server's "refresh token is
//  invalid" error – as `invalid_request`, not `invalid_grant`. That answer
//  ends the session; other bad requests do not.
//

@testable import StudIpPlatform
import XCTest

final class RevokedRefreshTokenTests: XCTestCase {
    /// Recorded from the plugin's token endpoint after removing a device.
    private static let revoked = Data(#"""
    {"error":"invalid_request","error_description":"The refresh token is invalid.","hint":"Token has been revoked","message":"The refresh token is invalid."}
    """#.utf8)

    func test_revokedRefreshToken_isADeadGrant() {
        XCTAssertTrue(OAuth2AuthService.isDeadGrantResponse(status: 401, body: Self.revoked))
        XCTAssertTrue(OAuth2AuthService.isDeadGrantResponse(status: 400, body: Self.revoked))
    }

    func test_otherInvalidRequest_isNotADeadGrant() {
        let body = Data(#"{"error":"invalid_request","error_description":"Check the grant_type parameter"}"#.utf8)
        XCTAssertFalse(OAuth2AuthService.isDeadGrantResponse(status: 400, body: body))
    }

    func test_revokedTextOnAnotherStatus_isNotADeadGrant() {
        XCTAssertFalse(OAuth2AuthService.isDeadGrantResponse(status: 429, body: Self.revoked))
        XCTAssertFalse(OAuth2AuthService.isDeadGrantResponse(status: 503, body: Self.revoked))
    }
}
