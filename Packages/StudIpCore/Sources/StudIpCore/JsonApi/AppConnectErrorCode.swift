//
//  AppConnectErrorCode.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The application codes the app-connect plugin puts into `errors[0].code`
//  of its JSON:API error documents (``JsonApiError/code``). A route the
//  discovery announced can still be gone by the time the app calls it: the
//  discovery is cached, and the operator may switch the connection or the
//  feature off, or remove the plugin, in the meantime. Those answers send
//  the caller back to the core way; every other failure stays an error.
//

import Foundation

/// Application codes of the app-connect plugin's error answers.
public enum AppConnectErrorCode: String, Sendable, CaseIterable {
    /// The whole app connection is switched off (`404`).
    case disabled = "app-connect-disabled"
    /// The feature the route belongs to is switched off (`404`).
    case featureOff = "app-connect-feature-off"
    /// The calendar-key feature is switched off (`404`).
    case icalKeyDisabled = "app-connect-ical-key-disabled"
    /// The web-login feature is switched off (`404`).
    case webLoginDisabled = "app-connect-web-login-disabled"
    /// The token belongs to another OAuth2 client (`403`).
    case wrongClient = "app-connect-wrong-client"
    /// The route needs the app's own token (`401`).
    case tokenRequired = "app-connect-token-required"
    /// Not signed in (`401`).
    case signInRequired = "app-connect-sign-in-required"
    /// Too many requests of this kind for the person (`429`).
    case tooManyRequests = "app-connect-too-many-requests"
    /// root has blocked the person for the app; the token is revoked (`403`).
    case accessBlocked = "app-connect-access-blocked"
    /// The operator keeps admin and root out of the app (`403`).
    case accessPrivileged = "app-connect-access-privileged"

    /// The device is registered already (`409`): what the app asked for is
    /// the case.
    case alreadyRegistered = "app-connect-already-registered"

    /// Codes that mean the route is switched off on the site.
    static let switchedOff: Set<AppConnectErrorCode> = [.disabled, .featureOff, .icalKeyDisabled, .webLoginDisabled]

    /// The `code` values the contract counts as a correct rejection rather
    /// than a real problem (its `refused` category). Kept as raw strings, not
    /// as `AppConnectErrorCode` cases, because the contract names one the app
    /// never acts on and so does not model (`app-connect-no-logo`): it still
    /// must not be mistaken for a reportable error.
    static let policyRejectionCodes: Set<String> = Set(AppConnectErrorCode.allCases.map(\.rawValue))
        .union(["app-connect-no-logo"])
}

/// A failed app call worth reporting: a server error, or a plugin answer that
/// says the app sent something wrong. Carries what the person can hand to
/// support – the status, the app-connect code if the plugin named one, and
/// the log reference if the plugin set one. Nothing device- or person-bound.
public struct JsonApiServerProblem: Sendable, Equatable {
    public let status: Int
    public let code: String?
    public let reference: String?

    public init(status: Int, code: String?, reference: String?) {
        self.status = status
        self.code = code
        self.reference = reference
    }
}

public extension JsonApiServerProblem {
    /// What an app-connect code starts with.
    static let codePrefix = "app-connect-"
    /// Longest code taken over from an answer.
    static let maxCodeLength = 64

    /// `code` when it is one the plugin could have set; anything else in
    /// that field is server text the person cannot use.
    static func shownCode(_ code: String?) -> String? {
        guard let code, code.hasPrefix(self.codePrefix), code.utf8.count <= self.maxCodeLength,
              code.utf8.allSatisfy({ (0x21 ... 0x7E).contains($0) })
        else { return nil }
        return code
    }
}

/// Why the plugin refuses the person's app access altogether, so the app can
/// end the session and tell them, instead of a bare connection error. The web
/// stays usable in every case.
public enum AccessRefusal: String, Sendable, Equatable {
    /// root blocked the person for the app (`app-connect-access-blocked`).
    case blocked
    /// The operator keeps admin and root out of the app (`app-connect-access-privileged`).
    case privileged
    /// The site requires the app check and the request carried no proof
    /// (`app_connect_attestation_required`): the app is too old, or the
    /// device could not attest.
    case attestationRequired
    /// The proof of the app or the device did not hold
    /// (`app_connect_attestation_invalid`): not the store app, or a device
    /// whose key the site does not accept.
    case attestationInvalid

    /// The refusal `code` stands for, `nil` for every other code.
    public init?(appConnectCode code: String?) {
        switch code.flatMap(AppConnectErrorCode.init(rawValue:)) {
        case .accessBlocked: self = .blocked
        case .accessPrivileged: self = .privileged
        default: return nil
        }
    }

    /// Member of the plugin's OAuth error document that carries the code.
    /// The token endpoint answers a refused person like a dead or unknown
    /// grant and names the reason only there.
    public static let tokenErrorMember = "app_connect_code"

    /// OAuth `error` values of a refused app check (contract `attestation.md`).
    public static let attestationErrors: [String: AccessRefusal] = [
        "app_connect_attestation_required": .attestationRequired,
        "app_connect_attestation_invalid": .attestationInvalid
    ]

    /// The refusal a failed token answer names, `nil` when it names none.
    public init?(tokenErrorBody body: Data) {
        guard let document = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
        self.init(tokenErrorDocument: document)
    }

    /// The refusal of a decoded OAuth error document: the `app_connect_code`
    /// member, or the `error` of a refused app check.
    public init?(tokenErrorDocument document: [String: Any]) {
        if let refusal = AccessRefusal(appConnectCode: document[Self.tokenErrorMember] as? String) {
            self = refusal
        } else if let error = document["error"] as? String, let refusal = Self.attestationErrors[error] {
            self = refusal
        } else {
            return nil
        }
    }
}

public extension JsonApiError {
    /// The app-connect code of the answer, `nil` for a code the plugin does
    /// not define or an answer without one.
    var appConnectCode: AppConnectErrorCode? {
        self.code.flatMap(AppConnectErrorCode.init(rawValue:))
    }

    /// The access refusal behind a `403` with the block or privileged code,
    /// `nil` for any other answer. The caller ends the session and shows the
    /// matching notice.
    var appAccessRefusal: AccessRefusal? {
        guard self.status == 403 else { return nil }
        return AccessRefusal(appConnectCode: self.code)
    }

    /// `true` when the plugin route is not there for this site: a switched-off
    /// code, or a `404` with any code or none – the plugin answers a removed
    /// or switched-off route with `404`, and a site without the plugin does
    /// too. The caller falls back to the core way; other failures are errors.
    var isAppConnectRouteSwitchedOff: Bool {
        if let code = self.appConnectCode, AppConnectErrorCode.switchedOff.contains(code) { return true }
        return self.status == 404
    }

    /// The reportable problem behind this error, or `nil` when the answer is
    /// expected and already handled elsewhere. Mirrors the plugin contract's
    /// `error` category: any `5xx`, or a plugin `4xx` whose code is not a
    /// correct rejection (the app sent something wrong). A `401` (token
    /// refresh), a `429` (rate limit), the `403` app-access refusals,
    /// a switched-off / missing route (core fallback) and a bare core `4xx`
    /// (`unclear`, judged only by the route) are deliberately excluded, so the
    /// app does not nag the person over an answer it already knows how to take.
    /// So is a `502`, `503` or `504` without a plugin code: maintenance or a
    /// proxy, which passes and which support cannot trace in the plugin's log.
    var reportableProblem: JsonApiServerProblem? {
        guard self.status >= 400, self.status < 600 else { return nil }
        if self.status == 401 || self.status == 429 { return nil }
        if self.appAccessRefusal != nil { return nil }
        if self.isAppConnectRouteSwitchedOff { return nil }
        let pluginCode = JsonApiServerProblem.shownCode(self.code)
        if (502 ... 504).contains(self.status), pluginCode == nil { return nil }
        let isServerError = self.status >= 500
        let isPluginAppError = pluginCode.map { AppConnectErrorCode.policyRejectionCodes.contains($0) == false }
        guard isServerError || isPluginAppError == true else { return nil }
        return JsonApiServerProblem(status: self.status, code: pluginCode, reference: self.reference)
    }
}
