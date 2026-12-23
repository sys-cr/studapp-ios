//
//  ConnectModels.swift
//  App / Features / Login
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Values of the connect flow: the instance waiting for confirmation, the
//  texts shown for errors and notices, and the services the flow uses.
//

import Foundation
import StudIpCore
import StudIpPlatform

/// An instance the person is asked to confirm.
struct ConnectCandidate: Equatable {
    /// Host (and port) the discovery was fetched from.
    let address: InstanceAddress
    /// Sign-in data built from the discovery.
    let organization: Organization
    /// Pairing code from the link or QR code, if any.
    let code: PairingCode?
    /// The instance accepts pairing codes.
    let supportsPairing: Bool
    /// The instance runs app-connect; `false` only for the developer's test
    /// instance without the plugin, which has no device registration.
    let hasAppConnect: Bool

    init(address: InstanceAddress, discovery: InstanceDiscovery, code: PairingCode?) {
        self.address = address
        self.organization = discovery.organization
        self.code = code
        self.supportsPairing = discovery.supportsPairing
        self.hasAppConnect = true
    }

    /// An instance without app-connect (debug builds only).
    init(address: InstanceAddress, organization: Organization) {
        self.address = address
        self.organization = organization
        self.code = nil
        self.supportsPairing = false
        self.hasAppConnect = false
    }

    private init(copy other: ConnectCandidate, code: PairingCode?) {
        self.address = other.address
        self.organization = other.organization
        self.code = code
        self.supportsPairing = other.supportsPairing
        self.hasAppConnect = other.hasAppConnect
    }

    /// A code is at hand and the instance takes it.
    var canRedeem: Bool {
        self.code != nil && self.supportsPairing
    }

    /// A code came with the link, but the instance has pairing switched off.
    var pairingUnavailable: Bool {
        self.code != nil && self.supportsPairing == false
    }

    /// The same instance without the code, after it was refused.
    func withoutCode() -> ConnectCandidate {
        ConnectCandidate(copy: self, code: nil)
    }
}

/// What went wrong, as a key of `Localizable.xcstrings`.
enum ConnectMessage: String, Equatable {
    case invalidAddress = "connect.error.invalid_address"
    case invalidLink = "connect.error.invalid_link"
    case unreachable = "connect.error.unreachable"
    case notAvailable = "connect.error.not_available"
    case updateRequired = "connect.error.update_required"
    case invalidDiscovery = "connect.error.invalid_discovery"
    case codeRejected = "connect.error.code_rejected"
    case rateLimited = "connect.error.rate_limited"
    case pairingDisabled = "connect.error.pairing_disabled"
    case registrationFailed = "connect.error.registration_failed"
    case signInFailed = "connect.error.sign_in_failed"

    /// The address answers, but not as a site the app can connect to:
    /// offer to ask the Stud.App support for the connection.
    var offersConnectionRequest: Bool {
        self == .notAvailable || self == .invalidDiscovery
    }

    /// The message for `error`; `nil` when the person cancelled.
    init?(_ error: Error) {
        switch error {
        case let error as DiscoveryError: self = Self.message(for: error)
        case let error as PairingError: self = Self.message(for: error)
        case is DeviceRegistrationError: self = .registrationFailed
        case AuthError.userCancelled, is CancellationError: return nil
        case AuthError.networkUnavailable: self = .unreachable
        default: self = .signInFailed
        }
    }

    /// A log line for `error` without personal data: the case of the app's
    /// own error enums, otherwise only the error type.
    static func logReason(_ failure: Error) -> String {
        switch failure {
        case let known as DiscoveryError: "DiscoveryError.\(known)"
        case let known as PairingError: "PairingError.\(known)"
        case let known as DeviceRegistrationError: "DeviceRegistrationError.\(known)"
        case let known as AuthError: "AuthError.\(Self.caseName(known))"
        default: String(reflecting: type(of: failure))
        }
    }

    /// The case without associated values (they may carry server text).
    private static func caseName(_ value: Any) -> String {
        String(describing: value).prefix { $0 != "(" }.description
    }

    private static func message(for error: DiscoveryError) -> ConnectMessage {
        switch error {
        case .notAvailable: .notAvailable
        case .updateRequired: .updateRequired
        case .invalid: .invalidDiscovery
        case .unreachable: .unreachable
        }
    }

    private static func message(for error: PairingError) -> ConnectMessage {
        switch error {
        case .codeRejected: .codeRejected
        case .rateLimited: .rateLimited
        case .pairingDisabled: .pairingDisabled
        case .refused, .accessRefused: .signInFailed
        case .unreachable: .unreachable
        }
    }
}

/// A prepared mail to the Stud.App support asking for the connection of a
/// site the app cannot connect to yet. Nothing leaves the device before the
/// person sends it themselves.
enum ConnectionRequest {
    /// The `mailto:` URL; `address` is the site that failed, if known.
    static func mailtoURL(
        for address: InstanceAddress?,
        to recipient: String = ProjectAttribution.current.supportEmail
    ) -> URL? {
        let host = address?.id ?? ""
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = recipient
        components.queryItems = [
            URLQueryItem(name: "subject", value: host.isEmpty ? "Anbindung gewünscht" : "Anbindung gewünscht: \(host)"),
            URLQueryItem(name: "body", value: """
            Hallo Stud.App-Team,

            ich würde die Stud.App gern mit meiner Stud.IP-Installation nutzen.

            Adresse: \(host)
            Hochschule:

            Viele Grüße
            """)
        ]
        return components.url
    }
}

/// Why the connect screen is shown to a person who was connected before, or
/// why the site they just tried keeps them out.
enum ConnectNotice: String, Equatable {
    /// The device was removed in Stud.IP, or its sign-in expired.
    case deviceRemoved = "connect.notice.device_removed"
    /// A session from before sites were connected via their discovery.
    case reconnect = "connect.notice.reconnect"
    /// root blocked the person for the app; the web stays usable.
    case accessBlocked = "connect.notice.access_blocked"
    /// The operator keeps admin and root out of the app; the web stays usable.
    case accessPrivileged = "connect.notice.access_privileged"
    /// ``accessBlocked`` while connecting: there was no data to delete.
    case connectBlocked = "connect.notice.connect_blocked"
    /// ``accessPrivileged`` while connecting: there was no data to delete.
    case connectPrivileged = "connect.notice.connect_privileged"
    /// The site requires the app check and the app sent no proof: update it.
    case accessAttestationRequired = "connect.notice.access_attestation_required"
    /// The app or the device could not prove to be the Stud.App.
    case accessAttestationInvalid = "connect.notice.access_attestation_invalid"
    /// ``accessAttestationRequired`` while connecting.
    case connectAttestationRequired = "connect.notice.connect_attestation_required"
    /// ``accessAttestationInvalid`` while connecting.
    case connectAttestationInvalid = "connect.notice.connect_attestation_invalid"

    /// The notice for a session that ended because the plugin keeps the
    /// person out of the app.
    init(_ refusal: AccessRefusal) {
        switch refusal {
        case .blocked: self = .accessBlocked
        case .privileged: self = .accessPrivileged
        case .attestationRequired: self = .accessAttestationRequired
        case .attestationInvalid: self = .accessAttestationInvalid
        }
    }

    /// The notice for a connect step the plugin refused because of the
    /// person's app access, whichever step ran into it; `nil` for any other
    /// failure.
    init?(refusalIn error: Error) {
        let refusal: AccessRefusal? = switch error {
        case let AuthError.accessRefused(refusal): refusal
        case let PairingError.accessRefused(refusal): refusal
        case let DeviceRegistrationError.accessRefused(refusal): refusal
        case let error as JsonApiError: error.appAccessRefusal
        default: nil
        }
        guard let refusal, let notice = Self.whileConnecting[refusal] else { return nil }
        self = notice
    }

    /// The notice of each refusal while connecting: there was no data to delete.
    private static let whileConnecting: [AccessRefusal: ConnectNotice] = [
        .blocked: .connectBlocked,
        .privileged: .connectPrivileged,
        .attestationRequired: .connectAttestationRequired,
        .attestationInvalid: .connectAttestationInvalid
    ]

    /// Whether the notice is about the person's app access at one site.
    var isAccessRefusal: Bool {
        switch self {
        case .accessBlocked, .accessPrivileged, .connectBlocked, .connectPrivileged,
             .accessAttestationRequired, .accessAttestationInvalid,
             .connectAttestationRequired, .connectAttestationInvalid: true
        case .deviceRemoved, .reconnect: false
        }
    }
}

/// What the connect flow needs besides the auth service and the session
/// store; closures so tests can replace each of them.
struct ConnectServices {
    var discover: @Sendable (InstanceAddress) async throws -> InstanceDiscovery
    var deviceIdentity: @Sendable (_ orgId: String) throws -> DeviceIdentity
    var registerDevice: @Sendable (DeviceIdentity, Organization) async throws -> Void
    var signedInName: @Sendable (Organization) async throws -> String
    /// Remembers an operator's notice as confirmed for a site.
    var confirmNotice: @Sendable (_ orgId: String, _ version: String) async -> Void

    /// The production services. Registration and `users/me` use the tokens
    /// just stored; the organisation is not saved yet, so a failing token
    /// is not refreshed but fails the step.
    static func live(
        discovery: any InstanceDiscovering,
        authService: any AuthService,
        deviceIds: any DeviceIdStore,
        deviceName: String
    ) -> ConnectServices {
        let client: @Sendable (Organization) -> JsonApiClient = { organization in
            JsonApiClient(
                baseURL: organization.jsonApiBaseUrl,
                tokenProvider: { try await authService.validAccessToken(for: organization.id) },
                // The sign-in requests announce the app version too.
                appVersion: AppVersion.current
            )
        }
        return ConnectServices(
            discover: { try await discovery.discover($0) },
            deviceIdentity: { try DeviceIdentity(deviceId: deviceIds.deviceId(for: $0), name: deviceName) },
            registerDevice: { device, organization in
                try await DeviceRegistration.register(device, with: client(organization))
            },
            signedInName: { try await client($0).signedInUser().displayName },
            confirmNotice: { await DisclaimerConfirmationStore.shared.confirm(orgId: $0, version: $1) }
        )
    }
}
