//
//  AppAttestProvider.swift
//  StudIpPlatform / Auth / AppAttest
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Apple's App Attest (DeviceCheck) behind a protocol: the app creates a
//  key in the Secure Enclave, has Apple attest it once and signs later
//  requests with assertions. The site checks both itself (app-connect
//  contract `attestation.md`). The simulator has no App Attest; tests use
//  a stand-in.
//

import CryptoKit
import Foundation

/// Why App Attest failed, as far as the app acts on it.
public enum AppAttestFailure: Error, Equatable, Sendable {
    /// Apple's server or the system service does not answer right now; the
    /// key may be fine. Try again later with the same key and the same
    /// client data hash.
    case serverUnavailable
    /// The key is unusable, drop it and create a new one.
    case keyUnusable
}

/// App Attest as the app uses it.
public protocol AppAttestProvider: Sendable {
    /// Whether the device supports App Attest at all.
    var isSupported: Bool { get }

    /// Creates a new key and returns its id (base64).
    func generateKey() async throws -> String

    /// Has Apple attest the key over `clientDataHash`; returns the CBOR
    /// attestation object.
    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data

    /// Signs `clientDataHash` with the key; returns the CBOR assertion.
    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data
}

#if canImport(DeviceCheck)
    import DeviceCheck

    /// ``AppAttestProvider`` on `DCAppAttestService`.
    public struct DCAppAttestProvider: AppAttestProvider {
        /// Creates the provider.
        public init() {}

        /// `false` on the simulator and on devices without App Attest.
        public var isSupported: Bool {
            DCAppAttestService.shared.isSupported
        }

        /// Creates a new Secure Enclave key.
        public func generateKey() async throws -> String {
            do {
                return try await DCAppAttestService.shared.generateKey()
            } catch {
                throw Self.failure(error)
            }
        }

        /// Asks Apple to attest the key.
        public func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data {
            do {
                return try await DCAppAttestService.shared.attestKey(keyId, clientDataHash: clientDataHash)
            } catch {
                throw Self.failure(error)
            }
        }

        /// Signs with the key.
        public func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data {
            do {
                return try await DCAppAttestService.shared.generateAssertion(keyId, clientDataHash: clientDataHash)
            } catch {
                throw Self.failure(error)
            }
        }

        /// Only an error about the key itself condemns it: `invalidKey` and
        /// `invalidInput`, the answers for a key the device does not have.
        static func failure(_ error: Error) -> AppAttestFailure {
            switch (error as? DCError)?.code {
            case .invalidKey, .invalidInput: .keyUnusable
            default: .serverUnavailable
            }
        }
    }
#endif

/// Base64url without padding (RFC 4648 § 5), as the attestation fields
/// carry binary values.
enum Base64Url {
    static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ text: String) -> Data? {
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64)
    }
}

/// The message a device signs at a token refresh (contract
/// `attestation.md`, refresh signature): four lines, each ended by `\n`.
public enum RefreshProofMessage {
    /// The first line, naming the format of the message.
    public static let versionLine = "app-connect-refresh-v1"

    /// The UTF-8 message for this refresh.
    public static func message(clientId: String, refreshToken: String, time: Int) -> Data {
        let tokenHash = SHA256.hash(data: Data(refreshToken.utf8)).map { String(format: "%02x", $0) }.joined()
        return Data("\(self.versionLine)\n\(clientId)\n\(tokenHash)\n\(time)\n".utf8)
    }
}
