//
//  OAuth2TokensTests.swift
//  StudIpPlatformTests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for `OAuth2Tokens`.
//

@testable import StudIpPlatform
import XCTest

final class OAuth2TokensTests: XCTestCase {
    // MARK: - Init

    /// Tokens can be instantiated with required fields.
    func test_tokens_initWithRequiredFields() {
        let tokens = OAuth2Tokens(
            accessToken: "AT_value",
            refreshToken: "RT_value",
            expiresAt: Date(timeIntervalSinceNow: 3_600),
            scope: ["openid", "profile"]
        )

        XCTAssertEqual(tokens.accessToken, "AT_value")
        XCTAssertEqual(tokens.refreshToken, "RT_value")
        XCTAssertEqual(tokens.tokenType, "Bearer", "Default token type is Bearer")
        XCTAssertEqual(tokens.scope, ["openid", "profile"])
    }

    /// Tokens without a refresh token are valid (e.g. when the Stud.IP server
    /// only issues short-lived access tokens).
    func test_tokens_initWithoutRefreshToken() {
        let tokens = OAuth2Tokens(
            accessToken: "AT_value",
            refreshToken: nil,
            expiresAt: Date(timeIntervalSinceNow: 600),
            scope: ["openid"]
        )

        XCTAssertNil(tokens.refreshToken)
    }

    // MARK: - isExpired

    /// `isExpired` is `true` when `expiresAt` lies in the past.
    func test_tokens_isExpiredWhenExpiresInThePast() {
        let tokens = OAuth2Tokens(
            accessToken: "AT_value",
            refreshToken: "RT_value",
            expiresAt: Date(timeIntervalSinceNow: -10),
            scope: ["openid"]
        )

        XCTAssertTrue(tokens.isExpired)
    }

    /// `isExpired` is `false` when `expiresAt` lies in the future.
    func test_tokens_isNotExpiredWhenExpiresInTheFuture() {
        let tokens = OAuth2Tokens(
            accessToken: "AT_value",
            refreshToken: "RT_value",
            expiresAt: Date(timeIntervalSinceNow: 3_600),
            scope: ["openid"]
        )

        XCTAssertFalse(tokens.isExpired)
    }

    // MARK: - willExpireSoon

    /// `willExpireSoon(within:)` flips before expiry so the refresh
    /// coordinator can proactively refresh (no 401 for in-flight requests).
    func test_tokens_willExpireSoon() {
        let tokens = OAuth2Tokens(
            accessToken: "AT_value",
            refreshToken: "RT_value",
            expiresAt: Date(timeIntervalSinceNow: 30), // expires in 30 s
            scope: ["openid"]
        )

        XCTAssertTrue(
            tokens.willExpireSoon(within: 60),
            "Token expires within the next 60 s → soon"
        )
        XCTAssertFalse(
            tokens.willExpireSoon(within: 10),
            "Token expires only after 30 s → not soon yet (10 s window)"
        )
    }

    // MARK: - Codable

    /// Tokens JSON-roundtrip (for keychain persistence).
    func test_tokens_codableRoundtrip() throws {
        let original = OAuth2Tokens(
            accessToken: "AT_value",
            refreshToken: "RT_value",
            expiresAt: Date(timeIntervalSince1970: 1_800_000_000),
            scope: ["openid", "profile", "email"]
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(OAuth2Tokens.self, from: data)

        XCTAssertEqual(original, decoded)
    }
}
