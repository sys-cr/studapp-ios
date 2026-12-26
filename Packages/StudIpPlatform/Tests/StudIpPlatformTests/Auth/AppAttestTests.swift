//
//  AppAttestTests.swift
//  StudIpPlatform / Tests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The app's proof for sites with the app check (app-connect contract
//  `attestation.md`): which fields go out when, the refresh message, the
//  error policy of App Attest, and how the auth service carries the proof
//  and the refusals.
//

import CryptoKit
#if canImport(DeviceCheck)
    import DeviceCheck
#endif
import StudIpCore
@testable import StudIpPlatform
import XCTest

final class AppAttestTests: XCTestCase {
    private static let orgId = "studip.example.org"
    private static let challenge = "q2xsZW5nZS1vZi10aGlydHktdHdvLWJ5dGVzLWhlcmU"
    private static let observe = OrganizationAttestation(
        mode: .observe,
        challengeUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/app-connect/attestation/challenge")!
    )
    private static let enforce = OrganizationAttestation(mode: .enforce, challengeUrl: observe.challengeUrl)

    private var provider = MockAppAttestProvider()
    private var keys = InMemoryAppAttestKeyStore()
    private var challenges = ChallengeRecorder()
    private let suiteName = "test.de.studapp2.open.app-attest.\(UUID().uuidString)"

    override func setUp() {
        super.setUp()
        self.provider = MockAppAttestProvider()
        self.keys = InMemoryAppAttestKeyStore()
        self.challenges = ChallengeRecorder()
        AttestStubURLProtocol.reset()
    }

    override func tearDown() {
        AttestStubURLProtocol.reset()
        UserDefaults().removePersistentDomain(forName: self.suiteName)
        super.tearDown()
    }

    private func attestor(
        now: Date = Date(timeIntervalSince1970: 1_766_491_200),
        clock: SiteClock? = nil
    ) -> AppAttestDeviceAttestor {
        let challenges = self.challenges
        return AppAttestDeviceAttestor(
            provider: self.provider,
            keys: self.keys,
            outages: AppAttestOutageLog(defaults: UserDefaults(suiteName: self.suiteName)!),
            fetchChallenge: { url in
                await challenges.record(url)
                return Self.challenge
            },
            clock: clock,
            now: { now },
            sleep: { _ in }
        )
    }

    // MARK: - Refresh message

    /// The vector `contract/test-vectors/attestation/refresh-message.json`.
    func test_refreshMessage_matchesTheContractVector() {
        let message = RefreshProofMessage.message(
            clientId: "1fd2d9f1-6f53-4d5b-9c27-5e1f2d7a5c10",
            refreshToken: "def50200a1b2c3",
            time: 1_766_491_200
        )
        XCTAssertEqual(
            String(decoding: message, as: UTF8.self),
            "app-connect-refresh-v1\n1fd2d9f1-6f53-4d5b-9c27-5e1f2d7a5c10\n"
                + "b97c8c55bd49db713c513e69b9ff3d9a59a5e3729af4b1b95f2ca5509013ac42\n1766491200\n"
        )
        XCTAssertEqual(
            SHA256.hash(data: message).map { String(format: "%02x", $0) }.joined(),
            "2d361d66d4bd8d52f553481e3e15ae7e6663604c0ae01d2b1108a8ac12788184"
        )
    }

    // MARK: - Attestation

    func test_noBlock_orNoAppAttest_sendsNothing() async {
        let none = await self.attestor().attestationFields(orgId: Self.orgId, attestation: nil)
        XCTAssertEqual(none, .none)

        self.provider.supported = false
        let unsupported = await self.attestor().attestationFields(orgId: Self.orgId, attestation: Self.observe)
        XCTAssertEqual(unsupported, .none)
        let fetched = await self.challenges.urls
        XCTAssertEqual(fetched, [])
    }

    func test_attestation_newKeyOverTheHashOfTheChallengeBytes() async throws {
        let fields = await self.attestor().attestationFields(orgId: Self.orgId, attestation: Self.observe)

        XCTAssertEqual(
            fields.pairs.map(\.0),
            ["attestation_format", "attestation_challenge", "attestation", "attestation_key_id"]
        )
        XCTAssertEqual(fields.pairs[0].1, "apple-appattest")
        XCTAssertEqual(fields.pairs[1].1, Self.challenge)
        XCTAssertEqual(fields.pairs[2].1, Base64Url.encode(Data("attestation-key-1".utf8)))
        XCTAssertEqual(fields.attestedKeyId, "key-1")
        let challengeBytes = try XCTUnwrap(Base64Url.decode(Self.challenge))
        XCTAssertEqual(self.provider.attestedHashes, [Data(SHA256.hash(data: challengeBytes))])
        let fetched = await self.challenges.urls
        XCTAssertEqual(fetched, [Self.observe.challengeUrl])
        XCTAssertNil(self.keys.keyId(for: Self.orgId), "only kept once the site accepted it")
    }

    func test_attestation_retriesWhileAppleIsUnavailable_withTheSameKeyAndHash() async {
        self.provider.attestFailures = [.serverUnavailable, .serverUnavailable]

        let fields = await self.attestor().attestationFields(orgId: Self.orgId, attestation: Self.enforce)

        XCTAssertEqual(fields.attestedKeyId, "key-1")
        XCTAssertEqual(self.provider.generatedKeys, 1)
        XCTAssertEqual(Set(self.provider.attestedHashes).count, 1)
        XCTAssertEqual(self.provider.attestedHashes.count, 3)
    }

    func test_attestation_givesUpAfterThreeTries_andOnAnUnusableKey() async {
        self.provider.attestFailures = [.serverUnavailable, .serverUnavailable, .serverUnavailable]
        let unavailable = await self.attestor().attestationFields(orgId: Self.orgId, attestation: Self.enforce)
        XCTAssertEqual(unavailable, .none)

        self.provider.attestFailures = [.keyUnusable]
        let unusable = await self.attestor().attestationFields(orgId: Self.orgId, attestation: Self.enforce)
        XCTAssertEqual(unusable, .none)
    }

    func test_accepted_keepsTheAttestedKey_andForgetRemovesIt() async {
        let attestor = self.attestor()
        let fields = await attestor.attestationFields(orgId: Self.orgId, attestation: Self.observe)

        attestor.accepted(fields, orgId: Self.orgId)
        XCTAssertEqual(self.keys.keyId(for: Self.orgId), "key-1")
        attestor.forget(orgId: Self.orgId)
        XCTAssertNil(self.keys.keyId(for: Self.orgId))
    }

    // MARK: - Refresh

    func test_refresh_withAKey_signsTheRefreshMessage() async throws {
        try self.keys.save("key-9", for: Self.orgId)

        let fields = try await self.attestor().refreshFields(
            orgId: Self.orgId, clientId: "7", refreshToken: "rt", attestation: Self.enforce
        )

        XCTAssertEqual(fields.pairs.map(\.0), ["device_proof_format", "device_proof_time", "device_proof"])
        XCTAssertEqual(fields.pairs[1].1, "1766491200")
        XCTAssertEqual(fields.pairs[2].1, Base64Url.encode(Data("assertion-key-9".utf8)))
        XCTAssertNil(fields.attestedKeyId)
        let message = RefreshProofMessage.message(clientId: "7", refreshToken: "rt", time: 1_766_491_200)
        XCTAssertEqual(self.provider.assertedHashes, [Data(SHA256.hash(data: message))])
    }

    /// The device clock is an hour off; the site refuses a proof that is.
    func test_refresh_signsWithTheTimeOfTheSite_measuredOnce() async throws {
        try self.keys.save("key-9", for: Self.orgId)
        let siteTime = Date(timeIntervalSince1970: 1_766_494_800)
        let asked = ChallengeRecorder()
        let attestor = self.attestor(clock: SiteClock { url in
            await asked.record(url)
            return siteTime
        })

        for _ in 0 ..< 2 {
            let fields = try await attestor.refreshFields(
                orgId: Self.orgId, clientId: "7", refreshToken: "rt", attestation: Self.enforce
            )
            let time = try XCTUnwrap(TimeInterval(fields.pairs[1].1))
            XCTAssertEqual(time, siteTime.timeIntervalSince1970, accuracy: 10)
        }
        let requests = await asked.urls
        XCTAssertEqual(requests, [Self.enforce.challengeUrl])
    }

    func test_siteClock_withoutAnAnswer_usesTheDeviceClock_andAsksAgain() async {
        let deviceTime = Date(timeIntervalSince1970: 1_000)
        let asked = ChallengeRecorder()
        let clock = SiteClock(deviceTime: { deviceTime }, fetch: { url in
            await asked.record(url)
            return nil
        })
        for _ in 0 ..< 2 {
            let time = await clock.now(at: Self.enforce.challengeUrl)
            XCTAssertEqual(time, deviceTime)
        }
        let requests = await asked.urls
        XCTAssertEqual(requests.count, 2)
    }

    func test_refresh_withoutAKey_attestsUnderObserveOnly() async throws {
        let observed = try await self.attestor().refreshFields(
            orgId: Self.orgId, clientId: "7", refreshToken: "rt", attestation: Self.observe
        )
        XCTAssertEqual(observed.attestedKeyId, "key-1")

        let enforced = try await self.attestor().refreshFields(
            orgId: Self.orgId, clientId: "7", refreshToken: "rt", attestation: Self.enforce
        )
        XCTAssertEqual(enforced, .none)
        let none = try await self.attestor().refreshFields(
            orgId: Self.orgId,
            clientId: "7",
            refreshToken: "rt",
            attestation: nil
        )
        XCTAssertEqual(none, .none)
    }

    func test_refresh_aLostKeyIsDropped() async throws {
        try self.keys.save("key-9", for: Self.orgId)
        self.provider.assertionFailures = [.keyUnusable]

        let fields = try await self.attestor().refreshFields(
            orgId: Self.orgId, clientId: "7", refreshToken: "rt", attestation: Self.observe
        )

        XCTAssertNil(self.keys.keyId(for: Self.orgId))
        XCTAssertEqual(fields.attestedKeyId, "key-1", "observe: a new key is attested instead")
    }

    func test_refresh_retriesATemporaryFailure_withTheSameKey() async throws {
        try self.keys.save("key-9", for: Self.orgId)
        self.provider.assertionFailures = [.serverUnavailable, .serverUnavailable]

        let fields = try await self.attestor().refreshFields(
            orgId: Self.orgId, clientId: "7", refreshToken: "rt", attestation: Self.enforce
        )

        XCTAssertEqual(fields.pairs.last?.1, Base64Url.encode(Data("assertion-key-9".utf8)))
        XCTAssertEqual(self.keys.keyId(for: Self.orgId), "key-9")
    }

    func test_refresh_lastingTemporaryFailure_keepsTheKey_andWaitsOnlyWhereEnforced() async throws {
        try self.keys.save("key-9", for: Self.orgId)
        self.provider.assertionFailures = Array(repeating: .serverUnavailable, count: 3)
        do {
            _ = try await self.attestor().refreshFields(
                orgId: Self.orgId, clientId: "7", refreshToken: "rt", attestation: Self.enforce
            )
            XCTFail("a site that enforces the proof must not be asked without one")
        } catch AuthError.networkUnavailable {}

        self.provider.assertionFailures = Array(repeating: .serverUnavailable, count: 3)
        let observed = try await self.attestor().refreshFields(
            orgId: Self.orgId, clientId: "7", refreshToken: "rt", attestation: Self.observe
        )
        XCTAssertEqual(observed, .none)
        XCTAssertEqual(self.keys.keyId(for: Self.orgId), "key-9")
        XCTAssertEqual(self.provider.generatedKeys, 0)
    }

    /// A refresh `hours` after the first one, with App Attest failing or not.
    private func refresh(
        after hours: Double,
        failing: Bool = true,
        attestation: OrganizationAttestation = enforce
    ) async throws -> AttestationFields {
        self.provider.assertionFailures = failing ? Array(repeating: .serverUnavailable, count: 3) : []
        let now = Date(timeIntervalSince1970: 1_766_491_200 + hours * 3_600)
        return try await self.attestor(now: now).refreshFields(
            orgId: Self.orgId, clientId: "7", refreshToken: "rt", attestation: attestation
        )
    }

    private func assertWaits(after hours: Double, line: UInt = #line) async throws {
        do {
            _ = try await self.refresh(after: hours)
            XCTFail("the site must not be asked yet", line: line)
        } catch AuthError.networkUnavailable {}
    }

    func test_refresh_afterADayOfFailures_letsTheSiteDecide_andKeepsTheKey() async throws {
        try self.keys.save("key-9", for: Self.orgId)
        for hours in [0, 6, 12, 18] as [Double] {
            try await self.assertWaits(after: hours)
        }

        let fields = try await self.refresh(after: 24)

        XCTAssertEqual(fields, .none)
        XCTAssertEqual(self.keys.keyId(for: Self.orgId), "key-9")
    }

    func test_refresh_fewOrCrowdedFailures_areNoLastingOutage() async throws {
        try self.keys.save("key-9", for: Self.orgId)
        for hours in [0, 0.1, 0.2, 0.3, 0.4, 30, 30.5] as [Double] {
            try await self.assertWaits(after: hours)
        }
    }

    func test_refresh_aProofThatWorked_startsTheCountAnew() async throws {
        try self.keys.save("key-9", for: Self.orgId)
        for hours in [0, 6, 12, 18] as [Double] {
            try await self.assertWaits(after: hours)
        }
        let proof = try await self.refresh(after: 20, failing: false)
        XCTAssertFalse(proof.fields.isEmpty)

        try await self.assertWaits(after: 26)
    }

    func test_refresh_aClockSetBack_startsTheCountAnew() async throws {
        try self.keys.save("key-9", for: Self.orgId)
        for hours in [100, 106, 112, 118, 0, 24] as [Double] {
            try await self.assertWaits(after: hours)
        }
    }

    func test_refresh_signedOut_forgetsTheOutage() async throws {
        try self.keys.save("key-9", for: Self.orgId)
        for hours in [0, 6, 12, 18] as [Double] {
            try await self.assertWaits(after: hours)
        }
        self.attestor().forget(orgId: Self.orgId)
        try self.keys.save("key-10", for: Self.orgId)

        try await self.assertWaits(after: 24)
    }

    /// App Attest answers late: the sign-out has already removed everything.
    func test_refresh_failingAfterTheSignOut_writesNothing() async throws {
        for failure in [AppAttestFailure.serverUnavailable, .keyUnusable] {
            try self.keys.save("key-9", for: Self.orgId)
            self.provider.assertionFailures = Array(repeating: failure, count: 3)
            let keys = self.keys
            let attestor = self.attestor()
            self.provider.onAssertion = {
                attestor.forget(orgId: Self.orgId)
                try? keys.save("key-of-the-next-sign-in", for: Self.orgId)
            }

            do {
                _ = try await attestor.refreshFields(
                    orgId: Self.orgId, clientId: "7", refreshToken: "rt", attestation: Self.enforce
                )
                XCTFail("the session is over")
            } catch AuthError.notAuthenticated {}

            XCTAssertEqual(self.keys.keyId(for: Self.orgId), "key-of-the-next-sign-in")
            let defaults = try XCTUnwrap(UserDefaults(suiteName: self.suiteName))
            XCTAssertNil(defaults.object(forKey: AppAttestOutageLog.keyPrefix + Self.orgId))
        }
    }

    #if canImport(DeviceCheck)
        func test_onlyErrorsAboutTheKey_makeItUnusable() {
            XCTAssertEqual(DCAppAttestProvider.failure(DCError(.invalidKey)), .keyUnusable)
            XCTAssertEqual(DCAppAttestProvider.failure(DCError(.invalidInput)), .keyUnusable)
            XCTAssertEqual(DCAppAttestProvider.failure(DCError(.serverUnavailable)), .serverUnavailable)
            XCTAssertEqual(DCAppAttestProvider.failure(DCError(.unknownSystemFailure)), .serverUnavailable)
            XCTAssertEqual(DCAppAttestProvider.failure(URLError(.timedOut)), .serverUnavailable)
        }
    #endif

    // MARK: - Refusals

    func test_attestationErrors_areAccessRefusals() {
        XCTAssertEqual(
            AccessRefusal(tokenErrorBody: Data(#"{"error":"app_connect_attestation_required"}"#.utf8)),
            .attestationRequired
        )
        XCTAssertEqual(
            AccessRefusal(tokenErrorBody: Data(#"{"error":"app_connect_attestation_invalid"}"#.utf8)),
            .attestationInvalid
        )
        XCTAssertEqual(
            AccessRefusal(
                tokenErrorBody: Data(#"{"error":"invalid_grant","app_connect_code":"app-connect-access-blocked"}"#
                    .utf8)
            ),
            .blocked
        )
        XCTAssertNil(AccessRefusal(tokenErrorBody: Data(#"{"error":"invalid_grant"}"#.utf8)))
        XCTAssertFalse(OAuth2AuthService.isDeadGrantResponse(
            status: 400,
            body: Data(#"{"error":"app_connect_attestation_required"}"#.utf8)
        ))
    }

    // MARK: - Auth service

    func test_refresh_sendsTheProof_andKeepsTheKeyTheSiteAccepted() async throws {
        let storage = InMemoryTokenStorage()
        try await storage.saveTokens(Self.tokens, for: Self.orgId)
        let config = try Self.configuration(attestation: Self.observe)
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: AttestStubURLProtocol.makeSession(),
            attestor: self.attestor(),
            configurationProvider: { _ in config }
        )
        AttestStubURLProtocol.answer(
            status: 200,
            body: #"{"access_token":"a2","refresh_token":"r2","expires_in":3600}"#
        )

        _ = try await service.refresh(for: Self.orgId)

        let form = try XCTUnwrap(AttestStubURLProtocol.lastForm)
        XCTAssertEqual(form["grant_type"], "refresh_token")
        XCTAssertEqual(form["refresh_token"], "r1")
        XCTAssertEqual(form["attestation_format"], "apple-appattest")
        XCTAssertEqual(form["attestation_key_id"], "key-1")
        XCTAssertEqual(self.keys.keyId(for: Self.orgId), "key-1")
    }

    /// Signed out while the token request ran: the key id the sign-out
    /// removed must not come back with the late answer.
    func test_refreshFinishingAfterSignOut_storesNoKey() async throws {
        let storage = InMemoryTokenStorage()
        try await storage.saveTokens(Self.tokens, for: Self.orgId)
        let config = try Self.configuration(attestation: Self.observe)
        let arrived = DispatchSemaphore(value: 0)
        let gate = DispatchSemaphore(value: 0)
        AttestStubURLProtocol.beforeAnswer = {
            arrived.signal()
            gate.wait()
        }
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: AttestStubURLProtocol.makeSession(),
            attestor: self.attestor(),
            configurationProvider: { _ in config }
        )
        AttestStubURLProtocol.answer(
            status: 200,
            body: #"{"access_token":"a2","refresh_token":"r2","expires_in":3600}"#
        )

        let refresh = Task { try await service.refresh(for: Self.orgId) }
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                arrived.wait()
                continuation.resume()
            }
        }
        try await service.logout(for: Self.orgId)
        gate.signal()

        let result = await refresh.result
        XCTAssertThrowsError(try result.get())
        XCTAssertNil(self.keys.keyId(for: Self.orgId))
    }

    func test_refresh_refusedForTheAppCheck_endsTheSessionWithTheReason() async throws {
        let storage = InMemoryTokenStorage()
        try await storage.saveTokens(Self.tokens, for: Self.orgId)
        let config = try Self.configuration(attestation: Self.enforce)
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: AttestStubURLProtocol.makeSession(),
            attestor: self.attestor(),
            configurationProvider: { _ in config }
        )
        let reasons = RefusalRecorder()
        await service.setAccessRefusedHandler { _, reason, _ in await reasons.record(reason) }
        AttestStubURLProtocol.answer(
            status: 400,
            body: #"{"error":"app_connect_attestation_required","error_description":"x"}"#
        )

        do {
            _ = try await service.refresh(for: Self.orgId)
            XCTFail("expected a refusal")
        } catch AuthError.accessRefused(.attestationRequired) {}
        let recorded = await reasons.reasons
        XCTAssertEqual(recorded, [.attestationRequired])
    }

    func test_pairing_carriesTheAttestation() async throws {
        let service = OAuth2AuthService(
            storage: InMemoryTokenStorage(),
            urlSession: AttestStubURLProtocol.makeSession(),
            attestor: self.attestor(),
            configurationProvider: { _ in throw AuthError.notAuthenticated }
        )
        AttestStubURLProtocol.answer(status: 200, body: #"{"access_token":"a","refresh_token":"r","expires_in":3600}"#)

        _ = try await service.redeemPairingCode(
            XCTUnwrap(PairingCode("7K2M9QX4T8WZ3RBN6FJ5HCDV0A")),
            for: Self.organization(attestation: Self.enforce),
            device: DeviceIdentity(deviceId: "6f1c2b4a-8d3e-4f5a-9b7c-0d1e2f3a4b5c", name: "Phone")
        )

        let form = try XCTUnwrap(AttestStubURLProtocol.lastForm)
        XCTAssertEqual(form["device_id"], "6f1c2b4a-8d3e-4f5a-9b7c-0d1e2f3a4b5c")
        XCTAssertEqual(form["attestation_challenge"], Self.challenge)
        XCTAssertEqual(self.keys.keyId(for: Self.orgId), "key-1")
    }

    func test_pairing_refusedForTheAppCheck_namesTheReason() async throws {
        let service = OAuth2AuthService(
            storage: InMemoryTokenStorage(),
            urlSession: AttestStubURLProtocol.makeSession(),
            attestor: self.attestor(),
            configurationProvider: { _ in throw AuthError.notAuthenticated }
        )
        AttestStubURLProtocol.answer(status: 400, body: #"{"error":"app_connect_attestation_invalid"}"#)

        do {
            _ = try await service.redeemPairingCode(
                XCTUnwrap(PairingCode("7K2M9QX4T8WZ3RBN6FJ5HCDV0A")),
                for: Self.organization(attestation: Self.enforce),
                device: DeviceIdentity(deviceId: "6f1c2b4a-8d3e-4f5a-9b7c-0d1e2f3a4b5c", name: "Phone")
            )
            XCTFail("expected a refusal")
        } catch PairingError.accessRefused(.attestationInvalid) {}
        XCTAssertNil(self.keys.keyId(for: Self.orgId), "a refused key is not kept")
    }

    private func pair(with service: OAuth2AuthService, attestation: OrganizationAttestation?) async throws {
        _ = try await service.redeemPairingCode(
            XCTUnwrap(PairingCode("7K2M9QX4T8WZ3RBN6FJ5HCDV0A")),
            for: Self.organization(attestation: attestation),
            device: DeviceIdentity(deviceId: "6f1c2b4a-8d3e-4f5a-9b7c-0d1e2f3a4b5c", name: "Phone")
        )
    }

    /// Two sign-ins at once: whichever tokens are stored, their key is.
    func test_twoPairingsAtOnce_storeEachKeyWithItsTokens() async throws {
        let storage = KeyWatchingTokenStorage(keys: self.keys)
        let service = OAuth2AuthService(
            storage: storage,
            urlSession: AttestStubURLProtocol.makeSession(),
            attestor: self.attestor(),
            configurationProvider: { _ in throw AuthError.notAuthenticated }
        )
        AttestStubURLProtocol.answer(status: 200, body: #"{"access_token":"a","refresh_token":"r","expires_in":3600}"#)

        async let first: Void = self.pair(with: service, attestation: Self.enforce)
        async let second: Void = self.pair(with: service, attestation: Self.enforce)
        _ = try await (first, second)

        let keyAtWrite = await storage.keyAtWrite
        XCTAssertEqual(keyAtWrite.count, 2)
        XCTAssertNil(keyAtWrite.first ?? "none")
        XCTAssertNotNil(keyAtWrite.last ?? nil, "the first write was complete before the second began")
        XCTAssertNotEqual(keyAtWrite.last, self.keys.keyId(for: Self.orgId))
    }

    func test_pairingWithoutAProof_dropsTheKeyOfTheSessionItReplaces() async throws {
        try self.keys.save("key-old", for: Self.orgId)
        let service = OAuth2AuthService(
            storage: InMemoryTokenStorage(),
            urlSession: AttestStubURLProtocol.makeSession(),
            attestor: self.attestor(),
            configurationProvider: { _ in throw AuthError.notAuthenticated }
        )
        AttestStubURLProtocol.answer(status: 200, body: #"{"access_token":"a","refresh_token":"r","expires_in":3600}"#)

        try await self.pair(with: service, attestation: nil)

        XCTAssertNil(self.keys.keyId(for: Self.orgId))
    }

    // MARK: - Fixtures

    private static let tokens = OAuth2Tokens(
        accessToken: "a1",
        refreshToken: "r1",
        expiresAt: Date(timeIntervalSinceNow: -60),
        scope: ["api"],
        tokenType: "Bearer",
        sub: nil
    )

    private static func configuration(attestation: OrganizationAttestation) throws -> OAuth2Configuration {
        try OAuth2Configuration(organization: self.organization(attestation: attestation))
    }

    private static func organization(attestation: OrganizationAttestation?) -> Organization {
        Organization(
            id: self.orgId,
            title: "Musterstadt",
            shortTitle: "",
            jsonApiBaseUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/")!,
            oauth2AuthorizeUrl: URL(string: "https://studip.example.org/dispatch.php/api/oauth2/authorize")!,
            oauth2TokenUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/app-connect/token")!,
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.3",
            features: [],
            attestation: attestation
        )
    }
}

/// App Attest stand-in: keys `key-1`, `key-2`, …; objects and assertions
/// name the key they belong to.
final class MockAppAttestProvider: AppAttestProvider, @unchecked Sendable {
    private let lock = NSLock()
    var supported = true
    var attestFailures: [AppAttestFailure] = []
    var assertionFailures: [AppAttestFailure] = []
    /// Runs while App Attest is working on an assertion.
    var onAssertion: (() -> Void)?
    private(set) var generatedKeys = 0
    private(set) var attestedHashes: [Data] = []
    private(set) var assertedHashes: [Data] = []

    var isSupported: Bool {
        self.supported
    }

    func generateKey() async throws -> String {
        self.lock.withLock {
            self.generatedKeys += 1
            return "key-\(self.generatedKeys)"
        }
    }

    func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data {
        try self.lock.withLock {
            self.attestedHashes.append(clientDataHash)
            if self.attestFailures.isEmpty == false {
                throw self.attestFailures.removeFirst()
            }
            return Data("attestation-\(keyId)".utf8)
        }
    }

    func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data {
        self.onAssertion?()
        return try self.lock.withLock {
            if self.assertionFailures.isEmpty == false { throw self.assertionFailures.removeFirst() }
            self.assertedHashes.append(clientDataHash)
            return Data("assertion-\(keyId)".utf8)
        }
    }
}

/// Notes which key was stored when each token write began.
private actor KeyWatchingTokenStorage: TokenStorage {
    private let keys: InMemoryAppAttestKeyStore
    private var tokens: [String: OAuth2Tokens] = [:]
    private(set) var keyAtWrite: [String?] = []

    init(keys: InMemoryAppAttestKeyStore) {
        self.keys = keys
    }

    func saveTokens(_ tokens: OAuth2Tokens, for orgId: String) async throws {
        self.keyAtWrite.append(self.keys.keyId(for: orgId))
        self.tokens[orgId] = tokens
    }

    func loadTokens(for orgId: String) async throws -> OAuth2Tokens? {
        self.tokens[orgId]
    }

    func deleteTokens(for orgId: String) async throws {
        self.tokens[orgId] = nil
    }
}

private actor ChallengeRecorder {
    private(set) var urls: [URL] = []

    func record(_ url: URL) {
        self.urls.append(url)
    }
}

private actor RefusalRecorder {
    private(set) var reasons: [AccessRefusal] = []

    func record(_ reason: AccessRefusal) {
        self.reasons.append(reason)
    }
}

/// Answers every request with one fixed response and keeps the form of the
/// last request.
private final class AttestStubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = ""
    nonisolated(unsafe) static var lastForm: [String: String]?
    /// Runs before the answer goes out; blocks it while a test wants that.
    nonisolated(unsafe) static var beforeAnswer: (@Sendable () -> Void)?

    static func reset() {
        self.beforeAnswer = nil
        self.status = 200
        self.body = ""
        self.lastForm = nil
    }

    static func answer(status: Int, body: String) {
        self.status = status
        self.body = body
    }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AttestStubURLProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.lastForm = Self.form(of: self.request)
        Self.beforeAnswer?()
        let response = HTTPURLResponse(
            url: self.request.url!, statusCode: Self.status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
        self.client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func form(of request: URLRequest) -> [String: String] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4_096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                guard read > 0 else { break }
                data.append(buffer, count: read)
            }
            stream.close()
        }
        var components = URLComponents()
        components.percentEncodedQuery = String(decoding: data, as: UTF8.self)
        var form: [String: String] = [:]
        for item in components.queryItems ?? [] {
            form[item.name] = item.value
        }
        return form
    }
}
