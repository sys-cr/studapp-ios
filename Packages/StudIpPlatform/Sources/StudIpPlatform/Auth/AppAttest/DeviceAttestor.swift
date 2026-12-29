//
//  DeviceAttestor.swift
//  StudIpPlatform / Auth / AppAttest
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The proof that the app is the genuine Stud.App, for a site that asks
//  for it (discovery `attestation`, app-connect contract
//  `attestation.md`):
//
//    connecting  a new App Attest key, attested over a one-time challenge
//                of the site: `attestation_*` fields;
//    refresh     an assertion with that key over the refresh message:
//                `device_proof_*` fields; a site in `observe` mode that has
//                no key of the device yet gets an attestation instead.
//
//  A site without the block gets nothing, so the app does not talk to
//  Apple for it. Without App Attest (simulator, unsupported device) or when
//  it fails, the request goes out without a proof and the site decides. The
//  exception is a refresh at a site that enforces the proof while App Attest
//  is unavailable for the moment: it is not sent, because the refusal would
//  end the session. Once App Attest has failed for a day, it is sent all the
//  same: the refusal then tells the person to connect again, where the app
//  would otherwise look offline for good.
//

import CryptoKit
import Foundation
import OSLog
import StudIpCore

/// Form fields of a proof, in order, and the key id to remember once the
/// token endpoint accepted them.
public struct AttestationFields: Sendable, Equatable {
    /// The fields to add to the token request.
    public let fields: [Field]
    /// The id of a key attested in these fields, `nil` for an assertion
    /// or no proof.
    public let attestedKeyId: String?

    /// One form field.
    public struct Field: Sendable, Equatable {
        public let name: String
        public let value: String
    }

    /// No proof.
    public static let none = AttestationFields(fields: [], attestedKeyId: nil)

    /// The fields as name–value pairs.
    public var pairs: [(String, String)] {
        self.fields.map { ($0.name, $0.value) }
    }
}

/// Produces the proof of the app for a site.
public protocol DeviceAttesting: Sendable {
    /// The attestation of a pairing or a code exchange.
    func attestationFields(orgId: String, attestation: OrganizationAttestation?) async -> AttestationFields
    /// The proof of a refresh with `refreshToken`.
    ///
    /// - Throws: `AuthError.networkUnavailable` when the site enforces the
    ///   proof and App Attest cannot make it for the moment.
    func refreshFields(
        orgId: String,
        clientId: String,
        refreshToken: String,
        attestation: OrganizationAttestation?
    ) async throws -> AttestationFields
    /// The token endpoint accepted the request that carried `fields`.
    func accepted(_ fields: AttestationFields, orgId: String)
    /// Forgets the key of a site, at sign-out.
    func forget(orgId: String)
}

public extension DeviceAttesting {
    /// A new sign-in was accepted with `fields`: its key counts from here on,
    /// and without one the key of the session it replaces does not.
    func signedIn(with fields: AttestationFields, orgId: String) {
        if fields.attestedKeyId == nil { self.forget(orgId: orgId) }
        self.accepted(fields, orgId: orgId)
    }
}

/// ``DeviceAttesting`` with App Attest.
public final class AppAttestDeviceAttestor: DeviceAttesting, @unchecked Sendable {
    /// Fetches a one-time challenge from the site's challenge endpoint.
    public typealias ChallengeFetch = @Sendable (URL) async throws -> String

    private static let logger = Logger(subsystem: "de.studapp2.open", category: "auth")
    /// Waits before the second and third try when Apple's server is unavailable.
    static let retryDelays: [Duration] = [.seconds(1), .seconds(3)]

    private let provider: any AppAttestProvider
    private let keys: any AppAttestKeyStore
    private let outages: AppAttestOutageLog
    private let fetchChallenge: ChallengeFetch
    private let clock: SiteClock?
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async -> Void
    /// Keeps ``forget(orgId:)`` apart from what a late answer writes.
    private let lock = NSLock()

    /// - Parameters:
    ///   - provider: App Attest, or a stand-in in tests.
    ///   - keys: where the key id of each site is kept.
    ///   - outages: tells a lasting failure from a short one.
    ///   - fetchChallenge: the request to the challenge endpoint.
    ///   - clock: the site's time for the proof; the device clock without it.
    ///   - now: the device clock.
    ///   - sleep: the wait between two tries. Tests return at once.
    public init(
        provider: any AppAttestProvider,
        keys: any AppAttestKeyStore,
        outages: AppAttestOutageLog = AppAttestOutageLog(),
        fetchChallenge: @escaping ChallengeFetch,
        clock: SiteClock? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.provider = provider
        self.keys = keys
        self.outages = outages
        self.fetchChallenge = fetchChallenge
        self.clock = clock
        self.now = now
        self.sleep = sleep
    }

    /// A new key, attested over a fresh challenge of the site.
    public func attestationFields(orgId: String, attestation: OrganizationAttestation?) async -> AttestationFields {
        guard let attestation, self.provider.isSupported else { return .none }
        do {
            let challenge = try await self.fetchChallenge(attestation.challengeUrl)
            guard let challengeBytes = Base64Url.decode(challenge) else { return .none }
            let clientDataHash = Data(SHA256.hash(data: challengeBytes))
            let keyId = try await self.provider.generateKey()
            let object = try await self.retrying {
                try await self.provider.attestKey(keyId, clientDataHash: clientDataHash)
            }
            return AttestationFields(fields: [
                .init(name: "attestation_format", value: "apple-appattest"),
                .init(name: "attestation_challenge", value: challenge),
                .init(name: "attestation", value: Base64Url.encode(object)),
                .init(name: "attestation_key_id", value: keyId)
            ], attestedKeyId: keyId)
        } catch {
            // Only the kind of failure: App Attest's own errors name no person.
            let kind = (error as? AppAttestFailure).map { "\($0)" } ?? "challenge"
            Self.logger.info("App attestation skipped: \(kind, privacy: .public)")
            return .none
        }
    }

    /// An assertion with the site's key; under `observe` an attestation for
    /// a site that has no key of the device yet.
    public func refreshFields(
        orgId: String,
        clientId: String,
        refreshToken: String,
        attestation: OrganizationAttestation?
    ) async throws -> AttestationFields {
        guard let attestation, self.provider.isSupported else { return .none }
        if let keyId = self.keys.keyId(for: orgId) {
            let siteTime = await self.clock?.now(at: attestation.challengeUrl) ?? self.now()
            let time = Int(siteTime.timeIntervalSince1970)
            let message = RefreshProofMessage.message(clientId: clientId, refreshToken: refreshToken, time: time)
            let clientDataHash = Data(SHA256.hash(data: message))
            do {
                let assertion = try await self.retrying {
                    try await self.provider.generateAssertion(keyId, clientDataHash: clientDataHash)
                }
                self.outages.clear(orgId: orgId)
                return AttestationFields(fields: [
                    .init(name: "device_proof_format", value: "apple-appattest"),
                    .init(name: "device_proof_time", value: String(time)),
                    .init(name: "device_proof", value: Base64Url.encode(assertion))
                ], attestedKeyId: nil)
            } catch AppAttestFailure.serverUnavailable {
                let isLasting = try self.ifCurrent(keyId, orgId: orgId) {
                    self.outages.noteFailure(orgId: orgId, at: self.now())
                }
                Self.logger.info("App Attest assertion unavailable, key kept, lasting: \(isLasting, privacy: .public)")
                guard isLasting || attestation.mode == .observe else { throw AuthError.networkUnavailable }
                return .none
            } catch {
                // A restored backup or a reset Secure Enclave: the key is gone.
                Self.logger.info("App Attest assertion failed, key dropped")
                try self.ifCurrent(keyId, orgId: orgId) { try? self.keys.deleteKeyId(for: orgId) }
            }
        }
        guard attestation.mode == .observe else { return .none }
        return await self.attestationFields(orgId: orgId, attestation: attestation)
    }

    /// Remembers the key the site accepted.
    public func accepted(_ fields: AttestationFields, orgId: String) {
        guard let keyId = fields.attestedKeyId else { return }
        self.outages.clear(orgId: orgId)
        try? self.keys.save(keyId, for: orgId)
    }

    /// Forgets the site's key id.
    public func forget(orgId: String) {
        self.lock.withLock {
            self.outages.clear(orgId: orgId)
            try? self.keys.deleteKeyId(for: orgId)
        }
    }

    /// Runs `write` while `keyId` still belongs to the session. After a
    /// sign-out or a new sign-in the answer concerns a session that is over.
    private func ifCurrent<Value>(_ keyId: String, orgId: String, write: () -> Value) throws -> Value {
        try self.lock.withLock {
            guard self.keys.keyId(for: orgId) == keyId else { throw AuthError.notAuthenticated }
            return write()
        }
    }

    /// Runs `call` again, with the same key and hash, while App Attest is
    /// unavailable, as Apple asks.
    private func retrying(_ call: () async throws -> Data) async throws -> Data {
        var delays = Self.retryDelays[...]
        while true {
            do {
                return try await call()
            } catch AppAttestFailure.serverUnavailable {
                guard let delay = delays.popFirst() else { throw AppAttestFailure.serverUnavailable }
                await self.sleep(delay)
            }
        }
    }
}

/// ``DeviceAttesting`` that never proves anything: previews, UI tests and
/// sites that ask for nothing.
public struct NoDeviceAttestor: DeviceAttesting {
    /// Creates the stand-in.
    public init() {}

    public func attestationFields(orgId: String, attestation: OrganizationAttestation?) async -> AttestationFields {
        .none
    }

    public func refreshFields(
        orgId: String,
        clientId: String,
        refreshToken: String,
        attestation: OrganizationAttestation?
    ) async -> AttestationFields {
        .none
    }

    public func accepted(_ fields: AttestationFields, orgId: String) {}

    public func forget(orgId: String) {}
}

/// The request to a site's challenge endpoint (`POST`, no body, `201` with
/// `{"challenge": …}`).
public enum AttestationChallengeClient {
    /// Fetches one challenge over `urlSession`.
    public static func fetch(_ url: URL, using urlSession: URLSession, appVersion: String?) async throws -> String {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.announceAppVersion(appVersion)
        let (data, response) = try await urlSession.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 201,
              let body = try? JSONDecoder().decode(Answer.self, from: data),
              body.challenge.isEmpty == false, body.challenge.count <= 64
        else { throw URLError(.badServerResponse) }
        return body.challenge
    }

    private struct Answer: Decodable {
        let challenge: String
    }
}
