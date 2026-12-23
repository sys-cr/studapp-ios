//
//  DiscoveryValidatorTests.swift
//  StudIpCoreTests / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Every shared discovery fixture must reach the verdict the contract
//  names, and a valid answer must become the organisation the app signs in
//  with.
//

@testable import StudIpCore
import XCTest

final class DiscoveryValidatorTests: StudIpTestCase {
    private struct Index: Decodable {
        let host: String
        let cases: [Case]
    }

    private struct Case: Decodable {
        let file: String
        let app: String
        /// What the app makes of the `attestation` block, where the case has one.
        let attestation: String?
    }

    private static func fixture(_ name: String) throws -> Data {
        let base = (name as NSString).deletingPathExtension
        guard let url = Bundle.module.url(forResource: base, withExtension: "json", subdirectory: "Contract/discovery")
        else { throw MissingFixture(name: "Contract/discovery/\(base)") }
        return try Data(contentsOf: url)
    }

    private static let address = try? InstanceAddress(authority: "studip.example.org", allowLoopback: false)

    private func address() throws -> InstanceAddress {
        try XCTUnwrap(Self.address)
    }

    func test_contractFixtures() throws {
        let index = try JSONDecoder().decode(Index.self, from: Self.fixture("index.json"))
        let address = try InstanceAddress(authority: index.host, allowLoopback: false)
        XCTAssertEqual(index.cases.count, 15)
        for fixture in index.cases {
            let result = try DiscoveryValidator.validate(Self.fixture(fixture.file), for: address)
            if let expected = fixture.attestation {
                let mode = (try? result.get())?.organization.attestation?.mode.rawValue ?? "ignored"
                XCTAssertEqual(mode, expected, fixture.file)
            }
            switch (fixture.app, result) {
            case ("valid", .success), ("updateRequired", .failure(.updateRequired)), ("invalid", .failure(.invalid)):
                continue
            default:
                XCTFail("\(fixture.file): expected \(fixture.app), got \(result)")
            }
        }
    }

    func test_fullFixture_buildsTheOrganization() throws {
        let discovery = try DiscoveryValidator.validate(Self.fixture("full.json"), for: self.address()).get()
        let org = discovery.organization
        XCTAssertTrue(discovery.supportsPairing)
        XCTAssertEqual(org.id, "studip.example.org")
        XCTAssertEqual(org.title, "Universität Musterstadt")
        XCTAssertEqual(org.shortTitle, "UMS")
        XCTAssertEqual(org.jsonApiBaseUrl.absoluteString, "https://studip.example.org/jsonapi.php/v1/")
        XCTAssertEqual(org.oauth2TokenUrl.absoluteString, "https://studip.example.org/jsonapi.php/v1/app-connect/token")
        XCTAssertEqual(
            org.oauth2AuthorizeUrl.absoluteString,
            "https://studip.example.org/dispatch.php/api/oauth2/authorize"
        )
        XCTAssertEqual(org.oauth2ClientId, "7")
        XCTAssertEqual(org.oauth2RedirectUri, "de.studapp2.open:/oauth2/callback")
        XCTAssertEqual(org.oauth2Scopes, ["api"])
        XCTAssertEqual(org.studipVersion, "6.2.3")
        XCTAssertEqual(org.features, ["courses", "files", "de.example.quiz"])
        XCTAssertEqual(org.accentColorHex, "28497C")
        XCTAssertEqual(org.supportEmail, "support@uni-muster.example")
        XCTAssertEqual(org.studIpWebUrl?.absoluteString, "https://studip.example.org/")
        XCTAssertEqual(org.externalLinks.map(\.type), [.privacyPolicy])
        XCTAssertEqual(org.mensaProvider, MensaProvider(kind: .openmensa, canteenIds: [7, 8]))
        XCTAssertEqual(
            org.pollIntervals,
            OrganizationPollIntervals(blubberChannelSeconds: 10, blubberListSeconds: 30, blubberMaxBackoffSeconds: 300)
        )
        XCTAssertEqual(org.logoUrl?.absoluteString, "https://studip.example.org/assets/logo.svg")
        XCTAssertEqual(org.backgroundSyncIntervalMinutes, 30)
        XCTAssertNil(org.oauth2RevocationUrl, "the fixture names no revocation endpoint")
        XCTAssertTrue(OrganizationURLPolicy.hasConsistentEndpoints(org))
    }

    func test_minimalFixture_hasNoOptionalData() throws {
        let discovery = try DiscoveryValidator.validate(Self.fixture("minimal.json"), for: self.address()).get()
        XCTAssertFalse(discovery.supportsPairing)
        XCTAssertEqual(discovery.organization.shortTitle, "")
        XCTAssertTrue(discovery.organization.features.isEmpty)
        XCTAssertNil(discovery.organization.accentColorHex)
        XCTAssertNil(discovery.organization.mensaProvider)
        XCTAssertNil(discovery.organization.pollIntervals)
        XCTAssertNil(discovery.organization.logoUrl)
        XCTAssertNil(discovery.organization.backgroundSyncIntervalMinutes)
        XCTAssertNil(discovery.organization.oauth2RevocationUrl)
    }

    func test_fixtureFetchedFromAnotherHost_isInvalid() throws {
        let other = try InstanceAddress(authority: "other.example.org", allowLoopback: false)
        XCTAssertEqual(
            try DiscoveryValidator.validate(Self.fixture("minimal.json"), for: other),
            .failure(.invalid(.foreignOrigin))
        )
    }

    func test_localInstance_overHttp() throws {
        let address = try InstanceAddress(authority: "localhost:8032", allowLoopback: true)
        let body = Self.payload(base: "http://localhost:8032")
        let discovery = try DiscoveryValidator.validate(body, for: address).get()
        XCTAssertEqual(discovery.organization.id, "localhost:8032")
        XCTAssertEqual(discovery.organization.jsonApiBaseUrl.absoluteString, "http://localhost:8032/jsonapi.php/v1/")
        // Another port of the same host is another origin.
        let otherPort = try InstanceAddress(authority: "localhost:8062", allowLoopback: true)
        XCTAssertEqual(DiscoveryValidator.validate(body, for: otherPort), .failure(.invalid(.foreignOrigin)))
    }

    func test_plainHttpForARemoteHost_isInsecure() throws {
        let body = Self.payload(base: "http://studip.example.org")
        XCTAssertEqual(try DiscoveryValidator.validate(body, for: self.address()), .failure(.invalid(.insecureURL)))
    }

    func test_revocationEndpointOnAnotherHost_isInvalid() throws {
        let body = try Self.fixture("cross-host-revocation-endpoint.json")
        XCTAssertEqual(try DiscoveryValidator.validate(body, for: self.address()), .failure(.invalid(.foreignOrigin)))
    }

    func test_instanceBelowAPath_keepsThePathEverywhere() throws {
        let body = Self.payload(base: "https://studip.example.org/studip")
        let org = try DiscoveryValidator.validate(body, for: self.address()).get().organization
        XCTAssertEqual(org.id, "studip.example.org")
        XCTAssertEqual(org.jsonApiBaseUrl.absoluteString, "https://studip.example.org/studip/jsonapi.php/v1/")
        XCTAssertEqual(
            org.oauth2AuthorizeUrl.absoluteString,
            "https://studip.example.org/studip/dispatch.php/api/oauth2/authorize"
        )
        XCTAssertEqual(
            org.oauth2TokenUrl.absoluteString,
            "https://studip.example.org/studip/jsonapi.php/v1/app-connect/token"
        )
        XCTAssertEqual(org.studIpWebUrl?.absoluteString, "https://studip.example.org/studip/")
        XCTAssertEqual(org.webHomeUrl?.absoluteString, "https://studip.example.org/studip/")
        XCTAssertTrue(OrganizationURLPolicy.hasConsistentEndpoints(org))
        XCTAssertEqual(
            org.studIpWebRoot.flatMap { SiteURLs.page("dispatch.php/course/details?sem_id=c1", below: $0) }?
                .absoluteString,
            "https://studip.example.org/studip/dispatch.php/course/details?sem_id=c1"
        )
    }

    func test_instanceBelowAPath_withItsJsonApiOutsideIt_isInvalid() throws {
        let body = Data(String(decoding: Self.payload(base: "https://studip.example.org/studip"), as: UTF8.self)
            .replacingOccurrences(
                of: #""jsonApiUrl":"https://studip.example.org/studip/jsonapi.php/v1""#,
                with: #""jsonApiUrl":"https://studip.example.org/other/jsonapi.php/v1""#
            ).utf8)
        XCTAssertEqual(try DiscoveryValidator.validate(body, for: self.address()), .failure(.invalid(.outsideSite)))
    }

    func test_addressBelowAPath_namesTheOrganization() throws {
        let address = try InstanceAddress(authority: "studip.example.org", basePath: "/studip", allowLoopback: false)
        let org = try DiscoveryValidator.validate(Self.payload(base: "https://studip.example.org/studip"), for: address)
            .get().organization
        XCTAssertEqual(org.id, "studip.example.org/studip")
        XCTAssertEqual(org.jsonApiBaseUrl.absoluteString, "https://studip.example.org/studip/jsonapi.php/v1/")
    }

    func test_addressBelowAPath_withEndpointsOutsideIt_isInvalid() throws {
        let address = try InstanceAddress(authority: "studip.example.org", basePath: "/studip", allowLoopback: false)
        // The whole site at the root, or beside the base path.
        for base in ["https://studip.example.org", "https://studip.example.org/studip2"] {
            XCTAssertEqual(
                DiscoveryValidator.validate(Self.payload(base: base), for: address),
                .failure(.invalid(.outsideSite)),
                base
            )
        }
        // Only the token endpoint leaves the base path.
        let body = Data(String(decoding: Self.payload(base: "https://studip.example.org/studip"), as: UTF8.self)
            .replacingOccurrences(
                of: #""tokenEndpoint":"https://studip.example.org/studip/"#,
                with: #""tokenEndpoint":"https://studip.example.org/"#
            ).utf8)
        XCTAssertEqual(DiscoveryValidator.validate(body, for: address), .failure(.invalid(.outsideSite)))
    }

    func test_instanceBelowAPath_onAnotherHost_isStillForeign() throws {
        let body = Self.payload(base: "https://evil.example.net/studip")
        XCTAssertEqual(try DiscoveryValidator.validate(body, for: self.address()), .failure(.invalid(.foreignOrigin)))
    }

    func test_emptyScopesOrClientOrName_areInvalid() throws {
        let address = try self.address()
        XCTAssertEqual(
            DiscoveryValidator.validate(Self.payload(scopes: "[]"), for: address),
            .failure(.invalid(.scopes))
        )
        XCTAssertEqual(
            DiscoveryValidator.validate(Self.payload(clientId: ""), for: address),
            .failure(.invalid(.missingField))
        )
        XCTAssertEqual(
            DiscoveryValidator.validate(Self.payload(name: "  "), for: address),
            .failure(.invalid(.missingField))
        )
    }

    func test_brokenJsonOrVersion_isMalformed() throws {
        let address = try self.address()
        XCTAssertEqual(DiscoveryValidator.validate(Data("<html>".utf8), for: address), .failure(.invalid(.malformed)))
        XCTAssertEqual(
            DiscoveryValidator.validate(Data(#"{"payloadVersion":"1"}"#.utf8), for: address),
            .failure(.invalid(.malformed))
        )
        XCTAssertEqual(
            DiscoveryValidator.validate(Data(#"{"payloadVersion":0}"#.utf8), for: address),
            .failure(.invalid(.malformed))
        )
    }

    func test_badOptionalValues_areDroppedNotFatal() throws {
        let body = Self.payload(extraBlocks: """
        ,"branding":{"accentColor":"red"},
        "links":{"external":[{"type":"homepage","url":"http://www.example.org"},
                             {"type":"library","url":"https://lib.example.org"},
                             {"type":"unknown","url":"https://x.example.org"}],
                 "mensa":{"provider":"openmensa","canteenIds":[]}},
        "pollIntervals":{"blubberChannel":2,"blubberList":700},
        "features":{"courses":{"version":1},"files":{"version":0},"blubber":false,"odd":"yes"},
        "pairing":{"version":2}
        """)
        let discovery = try DiscoveryValidator.validate(body, for: self.address()).get()
        let org = discovery.organization
        XCTAssertNil(org.accentColorHex)
        XCTAssertEqual(org.externalLinks.map(\.type), [.library])
        XCTAssertNil(org.mensaProvider)
        XCTAssertNil(org.pollIntervals)
        XCTAssertEqual(org.features, ["courses"])
        XCTAssertFalse(discovery.supportsPairing, "only pairing version 1 is spoken")
    }

    func test_logoUrl_onlyHttpsWithoutCredentials() throws {
        func logo(_ value: String) throws -> URL? {
            let body = Self.payload(extraBlocks: ##","branding":{"accentColor":"#28497C","logoUrl":"## + value + "}")
            return try DiscoveryValidator.validate(body, for: self.address()).get().organization.logoUrl
        }
        XCTAssertEqual(try logo(#""https://cdn.example.org/logo.png""#)?.host, "cdn.example.org")
        XCTAssertNil(try logo(#""http://studip.example.org/logo.png""#))
        XCTAssertNil(try logo(#""https://user:pw@studip.example.org/logo.png""#))
        XCTAssertNil(try logo(#""javascript:alert(1)""#))
        XCTAssertNil(try logo("42"))
        let body = Self.payload(extraBlocks: ##","branding":{"accentColor":"#28497C","logoUrl":42}"##)
        let org = try DiscoveryValidator.validate(body, for: self.address()).get().organization
        XCTAssertEqual(org.accentColorHex, "28497C", "a bad logo keeps the colour")
    }

    func test_blubberMaxBackoff_isBoundedLikeTheOtherIntervals() throws {
        func intervals(_ block: String) throws -> OrganizationPollIntervals? {
            let body = Self.payload(extraBlocks: #","pollIntervals":"# + block)
            return try DiscoveryValidator.validate(body, for: self.address()).get().organization.pollIntervals
        }
        XCTAssertEqual(try intervals(#"{"blubberMaxBackoff":120}"#)?.blubberMaxBackoffSeconds, 120)
        XCTAssertNil(try intervals(#"{"blubberMaxBackoff":4}"#))
        XCTAssertNil(try intervals(#"{"blubberChannel":10,"blubberMaxBackoff":601}"#)?.blubberMaxBackoffSeconds)
    }

    func test_backgroundInterval_atLeastFifteenMinutes() throws {
        func minutes(_ block: String) throws -> Int? {
            let body = Self.payload(extraBlocks: #","sync":"# + block)
            return try DiscoveryValidator.validate(body, for: self.address()).get().organization
                .backgroundSyncIntervalMinutes
        }
        XCTAssertEqual(try minutes(#"{"backgroundIntervalMinutes":15}"#), 15)
        XCTAssertEqual(try minutes(#"{"backgroundIntervalMinutes":240}"#), 240)
        XCTAssertNil(try minutes(#"{"backgroundIntervalMinutes":14}"#))
        XCTAssertNil(try minutes(#"{"backgroundIntervalMinutes":"30"}"#))
        XCTAssertNil(try minutes("{}"))
    }

    func test_attestation_keepsModeAndChallengeEndpoint() throws {
        let discovery = try DiscoveryValidator.validate(Self.fixture("attestation-enforce.json"), for: self.address())
            .get()
        XCTAssertEqual(discovery.organization.attestation, try OrganizationAttestation(
            mode: .enforce,
            challengeUrl: XCTUnwrap(
                URL(string: "https://studip.example.org/jsonapi.php/v1/app-connect/attestation/challenge")
            )
        ))
        let minimal = try DiscoveryValidator.validate(Self.fixture("minimal.json"), for: self.address()).get()
        XCTAssertNil(minimal.organization.attestation)
    }

    func test_attestation_survivesTheStoredRecord() throws {
        let org = try DiscoveryValidator.validate(Self.fixture("attestation-observe.json"), for: self.address()).get()
            .organization
        let decoded = try JSONDecoder().decode(Organization.self, from: JSONEncoder().encode(org))
        XCTAssertEqual(decoded.attestation?.mode, .observe)
        XCTAssertEqual(decoded, org)
    }

    func test_revocationEndpoint_isKeptForTheLogout() throws {
        let body = try Self.fixture("revocation-endpoint.json")
        let org = try DiscoveryValidator.validate(body, for: self.address()).get().organization
        XCTAssertEqual(
            org.oauth2RevocationUrl?.absoluteString,
            "https://studip.example.org/jsonapi.php/v1/app-connect/revoke"
        )
    }

    func test_newFields_surviveTheSnapshotAndOlderSnapshotsStillDecode() throws {
        let body = Self.payload(
            extraOAuth: #","revocationEndpoint":"https://studip.example.org/revoke""#,
            extraBlocks: #","branding":{"logoUrl":"https://studip.example.org/logo.png"},"#
                + #""sync":{"backgroundIntervalMinutes":60},"pollIntervals":{"blubberMaxBackoff":90}"#
        )
        let org = try DiscoveryValidator.validate(body, for: self.address()).get().organization
        let decoded = try JSONDecoder().decode(Organization.self, from: JSONEncoder().encode(org))
        XCTAssertEqual(decoded, org)

        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(org)) as? [String: Any])
        for key in ["logoUrl", "oauth2RevocationUrl", "backgroundSyncIntervalMinutes"] {
            json[key] = nil
        }
        json["pollIntervals"] = ["blubberChannelSeconds": 10]
        let older = try JSONDecoder().decode(Organization.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(older.logoUrl)
        XCTAssertNil(older.oauth2RevocationUrl)
        XCTAssertNil(older.backgroundSyncIntervalMinutes)
        XCTAssertNil(older.pollIntervals?.blubberMaxBackoffSeconds)
    }

    func test_disclaimer_isMappedAndTolerant() throws {
        func disclaimer(_ block: String) throws -> OrganizationDisclaimer? {
            let payload = Self.payload(extraInstance: #","disclaimer":"# + block)
            return try DiscoveryValidator.validate(payload, for: self.address()).get().organization.disclaimer
        }
        // A full block maps through, the operator's words unchanged.
        XCTAssertEqual(
            try disclaimer(#"{"de":"Deutscher Hinweis","en":"English notice","version":"a1b2c3"}"#),
            OrganizationDisclaimer(de: "Deutscher Hinweis", en: "English notice", version: "a1b2c3")
        )
        // Empty English falls back to German (the plugin's server-side rule).
        XCTAssertEqual(try disclaimer(#"{"de":"Nur Deutsch","en":"","version":"v1"}"#)?.en, "Nur Deutsch")
        // A partial block is dropped, never fatal.
        XCTAssertNil(try disclaimer(#"{"de":"x","version":"v1"}"#))
        // An empty base text is dropped.
        XCTAssertNil(try disclaimer(#"{"de":"","en":"x","version":"v1"}"#))
        // No disclaimer announced.
        XCTAssertNil(try DiscoveryValidator.validate(Self.payload(), for: self.address()).get().organization.disclaimer)
    }

    func test_disclaimer_survivesTheSnapshot() throws {
        let body = Self.payload(extraInstance: #","disclaimer":{"de":"D","en":"E","version":"v1"}"#)
        let org = try DiscoveryValidator.validate(body, for: self.address()).get().organization
        XCTAssertEqual(org.disclaimer?.version, "v1")
        let decoded = try JSONDecoder().decode(Organization.self, from: JSONEncoder().encode(org))
        XCTAssertEqual(decoded, org)

        // An older snapshot without the key still decodes, with no notice.
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(org)) as? [String: Any])
        json["disclaimer"] = nil
        let older = try JSONDecoder().decode(Organization.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(older.disclaimer)
    }

    func test_eventPlaces_countOnlyInVersionOneAtTheKnownRoute() throws {
        func features(_ entry: String) throws -> Set<String> {
            let body = Self.payload(extraBlocks: #","features":{"eventPlaces":"# + entry + "}")
            return try DiscoveryValidator.validate(body, for: self.address()).get().organization.features
        }
        XCTAssertEqual(try features(#"{"version":1,"route":"app-connect/course-dates/places"}"#), ["eventPlaces"])
        XCTAssertEqual(try features(#"{"version":2,"route":"app-connect/course-dates/places"}"#), [])
        XCTAssertEqual(try features(#"{"version":1,"route":"app-connect/other"}"#), [])
        XCTAssertEqual(try features(#"{"version":1}"#), [])
        XCTAssertEqual(try features("false"), [])
    }

    func test_userLanguage_countsOnlyInVersionOneAtTheKnownRoute() throws {
        func features(_ entry: String) throws -> Set<String> {
            let body = Self.payload(extraBlocks: #","features":{"userLanguage":"# + entry + "}")
            return try DiscoveryValidator.validate(body, for: self.address()).get().organization.features
        }
        XCTAssertEqual(try features(#"{"version":1,"route":"app-connect/user-language"}"#), ["userLanguage"])
        XCTAssertEqual(try features(#"{"version":1,"route":"app-connect/other"}"#), [])
        XCTAssertEqual(try features("false"), [])
    }

    func test_webLogin_countsOnlyInVersionOneAtTheKnownRoute() throws {
        func features(_ entry: String) throws -> Set<String> {
            let body = Self.payload(extraBlocks: #","features":{"webLogin":"# + entry + "}")
            return try DiscoveryValidator.validate(body, for: self.address()).get().organization.features
        }
        XCTAssertEqual(try features(#"{"version":1,"route":"app-connect/web-login"}"#), ["webLogin"])
        XCTAssertEqual(try features(#"{"version":2,"route":"app-connect/web-login"}"#), [])
        XCTAssertEqual(try features(#"{"version":1,"route":"users/me/web-login-ticket"}"#), [])
        XCTAssertEqual(try features("false"), [])
    }

    func test_icalKey_countsOnlyInVersionOneAtTheKnownRoute() throws {
        func features(_ entry: String) throws -> Set<String> {
            let body = Self.payload(extraBlocks: #","features":{"icalKey":"# + entry + "}")
            return try DiscoveryValidator.validate(body, for: self.address()).get().organization.features
        }
        XCTAssertEqual(try features(#"{"version":1,"route":"app-connect/me/ical-key"}"#), ["icalKey"])
        XCTAssertEqual(try features(#"{"version":2,"route":"app-connect/me/ical-key"}"#), [])
        XCTAssertEqual(try features(#"{"version":1,"route":"app-connect/ical-key"}"#), [])
        XCTAssertEqual(try features(#"{"version":1}"#), [])
        XCTAssertEqual(try features("false"), [])
    }

    func test_userEvents_countOnlyInVersionOneAtTheKnownRoute() throws {
        func organization(_ entry: String) throws -> Organization {
            let body = Self.payload(extraBlocks: #","features":{"userEvents":"# + entry + "}")
            return try DiscoveryValidator.validate(body, for: self.address()).get().organization
        }
        let announced = try organization(#"{"version":1,"route":"app-connect/user-events"}"#)
        XCTAssertEqual(announced.features, ["userEvents"])
        XCTAssertTrue(UserEventsCapability.isEnabled(for: announced))
        XCTAssertEqual(try organization(#"{"version":2,"route":"app-connect/user-events"}"#).features, [])
        XCTAssertEqual(try organization(#"{"version":1,"route":"users/me/events"}"#).features, [])
        XCTAssertEqual(try organization(#"{"version":1}"#).features, [])
        let switchedOff = try organization("false")
        XCTAssertFalse(UserEventsCapability.isEnabled(for: switchedOff))
        XCTAssertTrue(switchedOff.isFeatureSwitchedOff(UserEventsCapability.featureKey))
    }

    func test_featuresSwitchedOff_areKeptApartFromAbsentOnes() throws {
        let body = Self.payload(
            extraBlocks: #","features":{"courses":{"version":1},"courseCatalogue":false,"blubber":false,"#
                + #""mensa":{"version":0},"messages":"yes"}"#
        )
        let org = try DiscoveryValidator.validate(body, for: self.address()).get().organization
        XCTAssertEqual(org.features, ["courses"])
        XCTAssertEqual(org.switchedOffFeatures, ["courseCatalogue", "blubber"])
        XCTAssertTrue(org.isFeatureSwitchedOff("courseCatalogue"))
        XCTAssertFalse(org.isFeatureSwitchedOff("mensa"), "an unusable entry is not a switch-off")
        XCTAssertFalse(CourseCatalogueCapability.isAvailable(for: org))
    }

    func test_courseCatalogueAnnouncedOrNotNamed_staysAvailable() throws {
        let on = Self.payload(extraBlocks: #","features":{"courseCatalogue":{"version":1}}"#)
        let onOrg = try DiscoveryValidator.validate(on, for: self.address()).get().organization
        XCTAssertTrue(onOrg.hasFeature("courseCatalogue"))
        XCTAssertTrue(CourseCatalogueCapability.isAvailable(for: onOrg))

        let minimal = try DiscoveryValidator.validate(Self.fixture("minimal.json"), for: self.address()).get()
        XCTAssertTrue(minimal.organization.switchedOffFeatures.isEmpty)
        XCTAssertTrue(CourseCatalogueCapability.isAvailable(for: minimal.organization))
    }

    func test_fullFixture_namesBlubberAsSwitchedOff() throws {
        let org = try DiscoveryValidator.validate(Self.fixture("full.json"), for: self.address()).get().organization
        XCTAssertEqual(org.switchedOffFeatures, ["blubber"])
    }

    func test_mensaLinkProvider() throws {
        let body = Self
            .payload(extraBlocks: #","links":{"mensa":{"provider":"link","url":"https://mensa.example.org"}}"#)
        let org = try DiscoveryValidator.validate(body, for: self.address()).get().organization
        XCTAssertEqual(org.mensaProvider?.kind, .link)
    }

    // MARK: - Payload builder

    private static func payload(
        base: String = "https://studip.example.org",
        name: String = "Universität Musterstadt",
        clientId: String = "7",
        scopes: String = #"["api"]"#,
        extraInstance: String = "",
        extraOAuth: String = "",
        extraBlocks: String = ""
    ) -> Data {
        Data("""
        {"payloadVersion":1,
         "instance":{"name":"\(name)","baseUrl":"\(base)","jsonApiUrl":"\(base)/jsonapi.php/v1","studipVersion":"6.3"\(
             extraInstance
         )},
         "oauth2":{"clientId":"\(clientId)","authorizationEndpoint":"\(base)/dispatch.php/api/oauth2/authorize",
                   "tokenEndpoint":"\(base)/jsonapi.php/v1/app-connect/token","pkce":"S256",
                   "scopes":\(scopes)\(extraOAuth)}\(extraBlocks)}
        """.utf8)
    }
}
