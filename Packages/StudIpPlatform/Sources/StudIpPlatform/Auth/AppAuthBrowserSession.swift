//
//  AppAuthBrowserSession.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Production implementation of BrowserAuthSession using AppAuth-iOS
//  (`OIDAuthorizationService`).
//
//  Purpose:
//    1. Generate the PKCE-S256 code verifier + code challenge (RFC 7636).
//    2. Assemble the authorization request with `code_challenge_method=S256`.
//    3. Open ASWebAuthenticationSession (via `OIDExternalUserAgentIOS`).
//    4. Check the `iss` of the authorization response (RFC 9207) against the
//       server the request went to, before the code travels anywhere.
//    5. Exchange the auth code from the redirect
//       (`de.studapp2.open:/oauth2/callback`) for tokens at the token endpoint.
//    6. Map tokens into the platform-neutral OAuth2Tokens format.
//
//  UIKit / AppAuth internals live **only here** – the rest of the app only
//  sees BrowserAuthSession (protocol) and OAuth2Tokens (domain type).
//
//  Constraints:
//     TLS 1.2 minimum – AppAuth's code exchange runs on
//                `URLSession.studAppHardened`, so a cross-origin redirect of
//                the token POST (code + PKCE verifier) is refused.
//     PKCE-S256 – generated automatically by AppAuth when the
//                authorization request is built with `code_challenge_method=S256`.
//     No PII in logs – auth codes/tokens are not logged. Each attempt logs
//                the public client configuration (org, client id, redirect
//                URI, authorize host) and the OAuth error code of a failure.
//     No PII in URLs – the redirect URI is the same fixed callback for
//                every organization, without any user identifier. It
//                therefore cannot tell organizations apart; the org record
//                keeps authorize and token endpoint on one origin
//                (`OrganizationURLPolicy.hasConsistentEndpoints`).
//

#if canImport(UIKit)

    import AppAuth
    import Foundation
    import os
    import StudIpCore
    import UIKit

    /// Lock-protected box around an awaiting OAuth continuation.
    ///
    /// Both the AppAuth callback and Task-cancellation can resume the
    /// awaiting continuation. `withCheckedThrowingContinuation`
    /// traps on double-resume; this box drops the second attempt
    /// silently so the cancellation race never crashes the process.
    /// `@unchecked Sendable`: the continuation is only touched under `lock`.
    private final class ContinuationBox: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<OAuth2Tokens, Error>?
        private var finished = false
        /// The result of a flow that ended before its continuation was
        /// attached: a task cancelled before it started.
        private var earlyResult: Result<OAuth2Tokens, Error>?

        func attach(_ continuation: CheckedContinuation<OAuth2Tokens, Error>) {
            self.lock.lock()
            let result = self.earlyResult
            self.earlyResult = nil
            if result == nil { self.continuation = continuation }
            self.lock.unlock()
            if let result { continuation.resume(with: result) }
        }

        /// `true` once the flow was resumed – by a result or by the caller's
        /// cancellation. The presenter checks it before opening the sheet:
        /// a cancel that arrived before the main-actor hop must not be
        /// followed by a browser sheet nobody waits for.
        var isFinished: Bool {
            self.lock.lock()
            defer { self.lock.unlock() }
            return self.finished
        }

        func resume(throwing error: Error) {
            self.resume(with: .failure(error))
        }

        func resume(returning value: OAuth2Tokens) {
            self.resume(with: .success(value))
        }

        private func resume(with result: Result<OAuth2Tokens, Error>) {
            self.lock.lock()
            let cont = self.continuation
            self.continuation = nil
            if cont == nil, self.finished == false { self.earlyResult = result }
            self.finished = true
            self.lock.unlock()
            cont?.resume(with: result)
        }
    }

    /// The authorization response handed to the task that runs the code
    /// exchange. AppAuth's response objects are immutable after creation.
    private struct UncheckedResponse: @unchecked Sendable {
        let value: OIDAuthorizationResponse
    }

    /// AppAuth-iOS-backed browser auth session for iPhone/iPad.
    ///
    /// **Threading:** the underlying `OIDAuthorizationService.present(_:presenting:callback:)` API
    /// **must be invoked from the main thread**. The wrapper hops there via
    /// `MainActor.run` so callers can enter from any actor.
    ///
    /// **Presenter:** we grab the current top-most `UIViewController` from the
    /// foreground-active `UIWindowScene`. This avoids passing UIKit types through
    /// the public API – the SwiftUI view does not need to know about it.
    ///
    /// **Session lifetime:** AppAuth-iOS returns an OIDExternalUserAgentSession
    /// token from `OIDAuthorizationService.present(...)` that keeps the
    /// browser-sheet session alive. If that token is not retained, the session may be
    /// deallocated before the callback fires – the continuation then hangs
    /// forever (`SWIFT TASK CONTINUATION MISUSE` warning + UI freeze).
    /// We hold the token in currentAgentSession (lock-protected, because it is
    /// reached across actor boundaries) and clear it in the callback.
    /// `@unchecked Sendable`: the only mutable state is guarded by `lock`.
    public final class AppAuthBrowserSession: BrowserAuthSession, @unchecked Sendable {
        private static let logger = Logger(subsystem: "de.studapp2.open", category: "auth")

        private let lock = NSLock()
        private var currentAgentSession: OIDExternalUserAgentSession?

        /// The app's version, announced with the code exchange.
        private let appVersion: String?

        /// Creates a browser session with no active authorization flow.
        public init(appVersion: String? = nil) {
            self.appVersion = appVersion
        }

        /// Runs the PKCE authorization-code flow in the system browser sheet and exchanges the code for tokens.
        public func authorize(
            configuration: OAuth2Configuration,
            scopes: [String]
        ) async throws -> OAuth2Tokens {
            try await self.authorize(configuration: configuration, scopes: scopes, tokenParameters: { [:] })
        }

        /// The flow with more fields in the code exchange, produced once the
        /// browser returned the code.
        public func authorize(
            configuration: OAuth2Configuration,
            scopes: [String],
            tokenParameters: @escaping TokenParameters
        ) async throws -> OAuth2Tokens {
            let request = Self.buildAuthorizationRequest(
                configuration: configuration,
                scopes: scopes
            )
            Self.logger.info(
                """
                Authorize start: org=\(configuration.organizationId, privacy: .public) \
                client_id=\(configuration.clientId, privacy: .public) \
                redirect_uri=\(configuration.redirectUri.absoluteString, privacy: .public) \
                host=\(configuration.authorizeUrl.host ?? "-", privacy: .public) \
                scopes=\(scopes.joined(separator: " "), privacy: .public)
                """
            )
            // The code exchange is a POST carrying the auth code and the PKCE
            // verifier: run it on the hardened session, which refuses to
            // follow a redirect to another origin with a body.
            OIDURLSessionProvider.setSession(URLSession.studAppHardened)
            // AppAuth automatically sets code_challenge_method=S256 (PKCE).
            return try await self.runAuthorizationFlow(request: request, tokenParameters: tokenParameters)
        }

        private static func buildAuthorizationRequest(
            configuration: OAuth2Configuration,
            scopes: [String]
        ) -> OIDAuthorizationRequest {
            let oidConfig = OIDServiceConfiguration(
                authorizationEndpoint: configuration.authorizeUrl,
                tokenEndpoint: configuration.tokenUrl
            )
            return OIDAuthorizationRequest(
                configuration: oidConfig,
                clientId: configuration.clientId,
                clientSecret: nil, // Public client
                scopes: scopes,
                redirectURL: configuration.redirectUri,
                responseType: OIDResponseTypeCode,
                additionalParameters: nil
            )
        }

        private func runAuthorizationFlow(
            request: OIDAuthorizationRequest,
            tokenParameters: @escaping TokenParameters
        ) async throws -> OAuth2Tokens {
            // Once-guard around the continuation. Two paths can resume
            // it: (a) the AppAuth callback, (b) Task-cancellation that
            // tears down the AppAuth session before its callback runs.
            // `withCheckedThrowingContinuation` traps on double-resume,
            // so we serialise via this small box and silently swallow
            // the second attempt.
            let box = ContinuationBox()
            let appVersion = self.appVersion

            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    box.attach(continuation)
                    Task { @MainActor [weak self] in
                        guard let self else {
                            box.resume(throwing: AuthError.malformedResponse(
                                reason: "BrowserSession was deallocated during setup"
                            ))
                            return
                        }
                        // Cancelled before this hop ran: the cancel handler
                        // found no session to close yet, so none may open.
                        guard box.isFinished == false else { return }
                        guard let presenter = Self.topMostViewController() else {
                            box.resume(throwing: AuthError.malformedResponse(
                                reason: "No presenter view controller available"
                            ))
                            return
                        }

                        // Normally non-ephemeral: the session shares its cookie
                        // jar with Safari, which is what lets a later "open in
                        // Stud.IP web" deeplink land already logged in
                        // (web-session handoff, variant A). The first sign-in
                        // after a sign-out is ephemeral instead – see
                        // FreshSignIn – so the previous person's web session
                        // cannot sign the next one in without asking.
                        guard let agent = OIDExternalUserAgentIOS(
                            presenting: presenter,
                            prefersEphemeralSession: FreshSignIn.isRequired()
                        ) else {
                            box.resume(throwing: AuthError.malformedResponse(
                                reason: "No external user agent available"
                            ))
                            return
                        }
                        // Authorization and code exchange are two steps on
                        // purpose: the response is checked (`iss`) before its
                        // code and PKCE verifier go to the token endpoint.
                        let agentSession = OIDAuthorizationService.present(
                            request,
                            externalUserAgent: agent
                        ) { [weak self] response, error in
                            // Null out the session token as soon as the
                            // callback runs so the browser sheet is
                            // released cleanly.
                            self?.lock.withLock { self?.currentAgentSession = nil }
                            Self.exchangeCode(
                                authorizationResponse: response,
                                error: error,
                                appVersion: appVersion,
                                tokenParameters: tokenParameters,
                                box: box
                            )
                        }

                        // Store the session token so AppAuth-iOS keeps
                        // the browser-sheet session alive until the
                        // callback fires.
                        self.lock.withLock { self.currentAgentSession = agentSession }
                        // A cancel that arrived while the sheet was being
                        // presented closes it right away.
                        if box.isFinished {
                            self.lock.withLock { self.currentAgentSession = nil }
                            agentSession.cancel()
                        }
                    }
                }
            } onCancel: {
                // Caller's Task was cancelled (e.g. the SwiftUI view
                // hosting `.task { … }` was dismissed mid-OAuth). Tear
                // down the AppAuth session so the browser sheet
                // closes, then resume the continuation. Whichever path
                // fires first wins thanks to `ContinuationBox`.
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let session = self.lock.withLock {
                        let current = self.currentAgentSession
                        self.currentAgentSession = nil
                        return current
                    }
                    session?.cancel()
                }
                box.resume(throwing: AuthError.userCancelled)
            }
        }

        /// Checks the authorization response and, if it holds up, exchanges
        /// its code for tokens.
        ///
        /// The `iss` check (RFC 9207) happens here, between the two requests:
        /// an answer that names a server other than the one the request went
        /// to never reaches a token endpoint. An answer without `iss` passes –
        /// Stud.IP does not send the parameter, and the app holds no issuer
        /// metadata that would let it demand one.
        private static func exchangeCode(
            authorizationResponse: OIDAuthorizationResponse?,
            error: Error?,
            appVersion: String?,
            tokenParameters: @escaping TokenParameters,
            box: ContinuationBox
        ) {
            if let error {
                self.logFailure(error)
                box.resume(throwing: self.mapError(error))
                return
            }
            guard let authorizationResponse else {
                box.resume(throwing: AuthError.malformedResponse(
                    reason: "AppAuth returned no authorization response"
                ))
                return
            }
            // Checked before the extra fields are made: a response that must
            // not reach the token endpoint needs no attestation either.
            do {
                _ = try self.checkedTokenRequest(for: authorizationResponse, appVersion: appVersion)
            } catch {
                box.resume(throwing: error)
                return
            }
            // The extra fields (device, attestation) are made now, so a
            // challenge does not age while the person signs in.
            let response = UncheckedResponse(value: authorizationResponse)
            Task {
                let parameters = await tokenParameters()
                let tokenRequest: OIDTokenRequest
                do {
                    tokenRequest = try self.checkedTokenRequest(
                        for: response.value,
                        appVersion: appVersion,
                        additionalParameters: parameters
                    )
                } catch {
                    box.resume(throwing: error)
                    return
                }
                OIDAuthorizationService.perform(
                    tokenRequest,
                    originalAuthorizationResponse: response.value
                ) { tokenResponse, error in
                    self.deliverAuthResult(tokenResponse: tokenResponse, error: error, box: box)
                }
            }
        }

        /// Builds the token request for an authorization response, or throws
        /// why the response must not reach the token endpoint.
        ///
        /// Two checks run first: the `iss` of the response must not name a
        /// server other than the one the request went to, and the response
        /// must carry a code. AppAuth reports an answer without `code` (and
        /// without `error`) as a success, and its `tokenExchangeRequest()`
        /// raises an Objective-C exception on such a response, which Swift
        /// cannot catch – so the code is checked here before that call.
        static func checkedTokenRequest(
            for authorizationResponse: OIDAuthorizationResponse,
            appVersion: String? = nil,
            additionalParameters: [String: String] = [:]
        ) throws -> OIDTokenRequest {
            let issuer = authorizationResponse.additionalParameters?["iss"] as? String
            let authorizeUrl = authorizationResponse.request.configuration.authorizationEndpoint
            if OrganizationURLPolicy.isForeignIssuer(issuer, for: authorizeUrl) {
                // Both values are public endpoint addresses, no PII.
                let named = issuer ?? "-"
                let host = authorizeUrl.host ?? "-"
                self.logger.error(
                    "Authorize refused: iss=\(named, privacy: .public) is not \(host, privacy: .public)"
                )
                throw AuthError.issuerMismatch
            }
            guard let code = authorizationResponse.authorizationCode, !code.isEmpty,
                  let tokenRequest = authorizationResponse.tokenExchangeRequest(
                      withAdditionalParameters: additionalParameters.isEmpty ? nil : additionalParameters,
                      additionalHeaders: appVersion.map { [AppVersionHeader.name: $0] }
                  )
            else {
                throw AuthError.malformedResponse(
                    reason: "Authorization response carries no code to exchange"
                )
            }
            return tokenRequest
        }

        /// Translates the token-exchange callback into either a typed
        /// `OAuth2Tokens` return or a typed `AuthError` throw on the
        /// awaiting continuation.
        private static func deliverAuthResult(
            tokenResponse: OIDTokenResponse?,
            error: Error?,
            box: ContinuationBox
        ) {
            if let error {
                self.logFailure(error)
                box.resume(throwing: self.mapError(error))
                return
            }
            guard let lastResponse = tokenResponse,
                  let accessToken = lastResponse.accessToken
            else {
                box.resume(throwing: AuthError.malformedResponse(
                    reason: "AppAuth returned no token response"
                ))
                return
            }
            let tokens = OAuth2Tokens(
                accessToken: accessToken,
                refreshToken: lastResponse.refreshToken,
                expiresAt: lastResponse.accessTokenExpirationDate
                    ?? Date(timeIntervalSinceNow: 3_600),
                scope: Self.parseScopes(lastResponse.scope),
                tokenType: lastResponse.tokenType ?? "Bearer",
                sub: Self.extractSub(idToken: lastResponse.idToken)
            )
            self.logger.info("Authorize done: tokens received")
            box.resume(returning: tokens)
        }

        /// Logs where a flow failed: the AppAuth domain separates the
        /// authorize step from the token exchange, and the OAuth `error`
        /// field (e.g. `invalid_client`) names the cause. Never tokens or
        /// codes; the server's free-text description stays private.
        private static func logFailure(_ error: Error) {
            let nsError = error as NSError
            let response = nsError.userInfo[OIDOAuthErrorResponseErrorKey] as? [String: Any]
            let oauthError = response?[OIDOAuthErrorFieldError] as? String ?? "-"
            let description = response?[OIDOAuthErrorFieldErrorDescription] as? String ?? "-"
            self.logger.error(
                """
                Authorize failed: domain=\(nsError.domain, privacy: .public) \
                code=\(nsError.code, privacy: .public) \
                error=\(oauthError, privacy: .public) \
                description=\(description, privacy: .private)
                """
            )
        }

        // MARK: - Mapping

        /// Maps AppAuth `NSError` codes to AuthError.
        static func mapError(_ error: Error) -> AuthError {
            let nsError = error as NSError

            // The answer of the plugin's token endpoint to a person who may
            // not use the app, or to an app that could not prove to be the
            // Stud.App: the OAuth error names the reason.
            if let answer = nsError.userInfo[OIDOAuthErrorResponseErrorKey] as? [String: Any],
               let refusal = AccessRefusal(tokenErrorDocument: answer) {
                return .accessRefused(refusal)
            }

            // AppAuth packs its domain into `OIDGeneralErrorDomain` /
            // `OIDOAuthAuthorizationErrorDomain`. The code values are defined
            // in `OIDError.h` (header). We map the common ones here.
            if nsError.domain == OIDGeneralErrorDomain {
                switch nsError.code {
                case OIDErrorCode.userCanceledAuthorizationFlow.rawValue:
                    return .userCancelled
                case OIDErrorCode.networkError.rawValue:
                    return .networkUnavailable
                default:
                    break
                }
            }

            if nsError.domain == OIDOAuthAuthorizationErrorDomain {
                // OAuth-specific errors have their own `OIDOAuthErrorFieldXxx` fields
                return .authorizationFailed(
                    status: nsError.code,
                    body: AuthError.scrubbedBody(nsError.localizedDescription)
                )
            }

            return .authorizationFailed(
                status: nsError.code,
                body: AuthError.scrubbedBody(nsError.localizedDescription)
            )
        }

        /// Parse the whitespace-separated scope list from the token response.
        private static func parseScopes(_ scope: String?) -> [String] {
            guard let scope, scope.isNotEmpty else { return [] }
            return scope.split(separator: " ").map(String.init)
        }

        /// Best-effort: extract the `sub` claim from the ID token.
        /// Tokens that do not include an `id_token` (Stud.IP 6.2 is OAuth 2.0
        /// only, no OIDC) return `nil` – KeychainTokenStorage then falls back
        /// to `"primary"` as the account name.
        private static func extractSub(idToken: String?) -> String? {
            guard let idToken else { return nil }
            let parts = idToken.split(separator: ".")
            guard parts.count >= 2 else { return nil }
            let payloadSegment = String(parts[1])
            guard let data = base64UrlDecode(payloadSegment),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let sub = json["sub"] as? String
            else {
                return nil
            }
            return sub
        }

        private static func base64UrlDecode(_ string: String) -> Data? {
            var base64 = string
                .replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            while base64.count % 4 != 0 {
                base64.append("=")
            }
            return Data(base64Encoded: base64)
        }

        // MARK: - Top-most VC lookup

        /// Returns the foreground-active `UIViewController` that can present
        /// the browser sheet.
        @MainActor
        private static func topMostViewController() -> UIViewController? {
            let scenes = UIApplication.shared.connectedScenes
            let activeScene = scenes
                .compactMap { $0 as? UIWindowScene }
                .first { $0.activationState == .foregroundActive }
                ?? scenes.compactMap { $0 as? UIWindowScene }.first

            guard let keyWindow = activeScene?.windows.first(where: { $0.isKeyWindow })
                ?? activeScene?.windows.first
            else {
                return nil
            }

            var topController = keyWindow.rootViewController
            while let presented = topController?.presentedViewController {
                topController = presented
            }
            return topController
        }
    }

#endif
