//
//  AuthorizationResponseCheckTests.swift
//  StudIpPlatformTests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for `AppAuthBrowserSession.checkedTokenRequest(for:)`, the step
//  between the browser sign-in and the token endpoint.
//
//  Verifies that a response naming a foreign issuer or carrying no code
//  ends as a typed `AuthError` – never as a token request, and never as
//  the Objective-C exception AppAuth raises for a response without code.
//

#if canImport(UIKit)

    import AppAuth
    @testable import StudIpPlatform
    import XCTest

    final class AuthorizationResponseCheckTests: XCTestCase {
        // MARK: - Fixtures

        private static let authorizeUrl = URL(string: "https://studip.example.org/dispatch.php/api/oauth2/authorize")!
        private static let tokenUrl = URL(string: "https://studip.example.org/dispatch.php/api/oauth2/token")!

        private func makeResponse(
            parameters: [String: String]
        ) -> OIDAuthorizationResponse {
            let configuration = OIDServiceConfiguration(
                authorizationEndpoint: Self.authorizeUrl,
                tokenEndpoint: Self.tokenUrl
            )
            let request = OIDAuthorizationRequest(
                configuration: configuration,
                clientId: "test-client",
                scopes: ["api"],
                redirectURL: URL(string: "de.studapp2.open:/oauth2/callback")!,
                responseType: OIDResponseTypeCode,
                additionalParameters: nil
            )
            var all: [String: String] = ["state": request.state ?? ""]
            all.merge(parameters) { _, new in new }
            return OIDAuthorizationResponse(
                request: request,
                parameters: all.mapValues { $0 as NSString }
            )
        }

        // MARK: - Cancellation

        /// A task cancelled before the sign-in starts gets its answer at
        /// once instead of waiting for a browser sheet that never opens.
        func test_authorizeInACancelledTask_endsAsCancelled() async throws {
            let configuration = try OAuth2Configuration(
                organizationId: "test-org",
                authorizeUrl: Self.authorizeUrl,
                tokenUrl: Self.tokenUrl,
                clientId: "test-client",
                redirectUri: XCTUnwrap(URL(string: "de.studapp2.open:/oauth2/callback")),
                scopes: ["api"]
            )
            let ended = self.expectation(description: "authorize returned")
            let flow = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                defer { ended.fulfill() }
                return try await AppAuthBrowserSession().authorize(configuration: configuration, scopes: ["api"])
            }

            await self.fulfillment(of: [ended], timeout: 5)
            do {
                _ = try await flow.value
                XCTFail("expected a cancellation")
            } catch AuthError.userCancelled {}
        }

        // MARK: - Code

        /// A response with a code yields the token request for that code.
        func test_responseWithCode_buildsTokenRequest() throws {
            let response = self.makeResponse(parameters: ["code": "abc123"])

            let tokenRequest = try AppAuthBrowserSession.checkedTokenRequest(for: response)

            XCTAssertEqual(tokenRequest.authorizationCode, "abc123")
            XCTAssertEqual(tokenRequest.configuration.tokenEndpoint, Self.tokenUrl)
            XCTAssertNotNil(tokenRequest.codeVerifier)
        }

        func test_tokenRequest_announcesTheAppVersion() throws {
            let response = self.makeResponse(parameters: ["code": "abc123"])
            let request = try AppAuthBrowserSession.checkedTokenRequest(for: response, appVersion: "1.4.0").urlRequest()
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-App-Version"), "1.4.0")
            XCTAssertEqual(request.url, Self.tokenUrl)
        }

        /// The token endpoint names a refused person next to the OAuth error.
        func test_codeExchangeError_namesARefusedPerson() {
            func mapped(_ code: String?) -> AuthError {
                var answer: [String: NSObject & NSCopying] = ["error": "invalid_grant" as NSString]
                if let code { answer["app_connect_code"] = code as NSString }
                return AppAuthBrowserSession.mapError(OIDErrorUtilities.oAuthError(
                    withDomain: OIDOAuthTokenErrorDomain, oAuthResponse: answer, underlyingError: nil
                ))
            }
            XCTAssertEqual(mapped("app-connect-access-blocked"), .accessRefused(.blocked))
            XCTAssertEqual(mapped("app-connect-access-privileged"), .accessRefused(.privileged))
            for code in [nil, "app-connect-new-reason"] {
                guard case .authorizationFailed = mapped(code) else { return XCTFail("\(mapped(code))") }
            }
        }

        /// A response without code ends as `malformedResponse`, not as a crash.
        func test_responseWithoutCode_throwsMalformedResponse() {
            let response = self.makeResponse(parameters: [:])

            XCTAssertThrowsError(try AppAuthBrowserSession.checkedTokenRequest(for: response)) { error in
                guard case .malformedResponse = error as? AuthError else {
                    return XCTFail("Expected malformedResponse, got \(error)")
                }
            }
        }

        /// An empty code counts as no code.
        func test_responseWithEmptyCode_throwsMalformedResponse() {
            let response = self.makeResponse(parameters: ["code": ""])

            XCTAssertThrowsError(try AppAuthBrowserSession.checkedTokenRequest(for: response)) { error in
                guard case .malformedResponse = error as? AuthError else {
                    return XCTFail("Expected malformedResponse, got \(error)")
                }
            }
        }

        // MARK: - Issuer

        /// A foreign `iss` is refused before any token request exists.
        func test_foreignIssuer_throwsIssuerMismatch() {
            let response = self.makeResponse(parameters: [
                "code": "abc123",
                "iss": "https://attacker.example.net"
            ])

            XCTAssertThrowsError(try AppAuthBrowserSession.checkedTokenRequest(for: response)) { error in
                XCTAssertEqual(error as? AuthError, .issuerMismatch)
            }
        }

        /// The issuer check runs before the code check.
        func test_foreignIssuerWithoutCode_throwsIssuerMismatch() {
            let response = self.makeResponse(parameters: ["iss": "https://attacker.example.net"])

            XCTAssertThrowsError(try AppAuthBrowserSession.checkedTokenRequest(for: response)) { error in
                XCTAssertEqual(error as? AuthError, .issuerMismatch)
            }
        }

        /// An `iss` naming the server the request went to passes.
        func test_ownIssuer_buildsTokenRequest() throws {
            let response = self.makeResponse(parameters: [
                "code": "abc123",
                "iss": "https://studip.example.org"
            ])

            let tokenRequest = try AppAuthBrowserSession.checkedTokenRequest(for: response)

            XCTAssertEqual(tokenRequest.authorizationCode, "abc123")
        }
    }

#endif
