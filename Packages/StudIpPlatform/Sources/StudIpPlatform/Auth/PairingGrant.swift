//
//  PairingGrant.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Redeeming a pairing code at the token endpoint of app-connect
//  (`grant_type=urn:studip:app-connect:pairing`). The only sign-in without
//  the system browser: a person already signed in to Stud.IP on a computer
//  creates the code on their profile page, and the app redeems it after
//  the person confirmed the host. The code is used once and never stored.
//

import Foundation
import StudIpCore

/// Why a pairing code could not be redeemed.
public enum PairingError: Error, Equatable, Sendable {
    /// Unknown, expired or already used (`invalid_grant`). The instance
    /// does not say which.
    case codeRejected
    /// Too many failed attempts from this network (`429 slow_down`).
    case rateLimited
    /// Pairing is switched off at the instance (`unsupported_grant_type`)
    /// or the app connection is gone.
    case pairingDisabled
    /// The person may not use the app at this instance.
    case accessRefused(AccessRefusal)
    /// The instance refused the app's client or the device data.
    case refused
    /// Network failure or an answer that is not a token response.
    case unreachable
}

/// What redeeming a pairing code gives the app.
public struct PairingResult: Equatable, Sendable {
    /// The tokens of the new sign-in.
    public let tokens: OAuth2Tokens
    /// Version of the operator's notice the person confirmed in Stud.IP by
    /// creating the code; `nil` when the instance names none.
    public let confirmedNoticeVersion: String?

    /// Creates a result.
    public init(tokens: OAuth2Tokens, confirmedNoticeVersion: String? = nil) {
        self.tokens = tokens
        self.confirmedNoticeVersion = confirmedNoticeVersion
    }
}

enum PairingGrant {
    static let grantType = "urn:studip:app-connect:pairing"

    /// The form POST of the grant (RFC 6749 § 3.2), with the fields of the
    /// app's attestation when the site asks for one.
    static func request(
        code: PairingCode,
        organization: Organization,
        device: DeviceIdentity,
        attestation: AttestationFields = .none
    ) -> URLRequest {
        var request = URLRequest(url: organization.oauth2TokenUrl)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Data(FormEncoding.encode([
            ("grant_type", self.grantType),
            ("client_id", organization.oauth2ClientId),
            ("code", code.value),
            ("device_id", device.deviceId),
            ("device_name", device.name),
            ("platform", DeviceIdentity.platform)
        ] + attestation.pairs).utf8)
        return request
    }

    /// Maps a non-2xx answer to the reason the person is told.
    static func error(status: Int, body: Data) -> PairingError {
        if (400 ..< 500).contains(status), let refusal = AccessRefusal(tokenErrorBody: body) {
            return .accessRefused(refusal)
        }
        let code = (try? JSONDecoder().decode(ErrorBody.self, from: body))?.error
        switch (status, code) {
        case (429, _), (_, "slow_down"):
            return .rateLimited
        case (_, "invalid_grant"):
            return .codeRejected
        case (_, "unsupported_grant_type"), (404, _):
            return .pairingDisabled
        case (_, "invalid_client"), (_, "invalid_request"), (400 ..< 500, _):
            return .refused
        default:
            return .unreachable
        }
    }

    /// The `app_connect_disclaimer` of a token answer, `nil` when it is
    /// missing or no string of 1 to 64 characters. The app stores the value,
    /// so nothing else gets in.
    static func confirmedNoticeVersion(in body: Data) -> String? {
        let answer = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        guard let version = answer?["app_connect_disclaimer"] as? String, (1 ... 64).contains(version.count)
        else { return nil }
        return version
    }

    private struct ErrorBody: Decodable {
        let error: String
    }
}

/// `application/x-www-form-urlencoded`: everything but the unreserved
/// characters is percent-encoded, so `+`, `&` and `=` in a value arrive
/// as they were.
enum FormEncoding {
    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    static func encode(_ fields: [(String, String)]) -> String {
        fields.map { "\(self.escape($0.0))=\(self.escape($0.1))" }.joined(separator: "&")
    }

    private static func escape(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: self.unreserved) ?? ""
    }
}
