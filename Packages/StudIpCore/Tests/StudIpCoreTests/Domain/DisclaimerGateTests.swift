//
//  DisclaimerGateTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The operator-notice gate shows a notice exactly when the site announces
//  one whose version is not the one already confirmed for that site, and it
//  picks the language variant from the device language. The confirmation
//  store remembers the version per site across restarts.
//

@testable import StudIpCore
import XCTest

final class DisclaimerGateTests: StudIpTestCase {
    // MARK: - Gate logic

    func test_noDisclaimerAnnounced_showsNothing() {
        let org = Self.organization(disclaimer: nil)
        XCTAssertNil(DisclaimerGate.pending(for: org, confirmedVersion: nil, languageCode: "de"))
        XCTAssertNil(DisclaimerGate.pending(for: org, confirmedVersion: "abc", languageCode: "de"))
    }

    func test_unconfirmedVersion_showsTheNotice() {
        let org = Self.organization(disclaimer: Self.disclaimer(version: "a1b2c3"))
        let pending = DisclaimerGate.pending(for: org, confirmedVersion: nil, languageCode: "de")
        XCTAssertEqual(pending?.orgId, "studip.example.org")
        XCTAssertEqual(pending?.version, "a1b2c3")
        XCTAssertEqual(pending?.text, "Deutscher Hinweis")
    }

    func test_sameVersionAlreadyConfirmed_showsNothing() {
        let org = Self.organization(disclaimer: Self.disclaimer(version: "a1b2c3"))
        XCTAssertNil(DisclaimerGate.pending(for: org, confirmedVersion: "a1b2c3", languageCode: "de"))
    }

    func test_changedVersion_showsTheNoticeAgain() {
        let org = Self.organization(disclaimer: Self.disclaimer(version: "new999"))
        let pending = DisclaimerGate.pending(for: org, confirmedVersion: "old111", languageCode: "de")
        XCTAssertEqual(pending?.version, "new999")
    }

    func test_languagePicksTheVariant() {
        let org = Self.organization(disclaimer: Self.disclaimer(version: "v1"))
        XCTAssertEqual(
            DisclaimerGate.pending(for: org, confirmedVersion: nil, languageCode: "en")?.text,
            "English notice"
        )
        XCTAssertEqual(
            DisclaimerGate.pending(for: org, confirmedVersion: nil, languageCode: "en-US")?.text,
            "English notice"
        )
        XCTAssertEqual(
            DisclaimerGate.pending(for: org, confirmedVersion: nil, languageCode: "de")?.text,
            "Deutscher Hinweis"
        )
        XCTAssertEqual(
            DisclaimerGate.pending(for: org, confirmedVersion: nil, languageCode: "fr")?.text,
            "Deutscher Hinweis",
            "anything that is not English gets German"
        )
    }

    func test_pendingIdentity_isPerSiteAndVersion() {
        let notice = PendingDisclaimer(orgId: "a.example", version: "v1", text: "x")
        XCTAssertEqual(notice.id, "a.example::v1")
    }

    // MARK: - Confirmation store

    func test_store_roundTripsPerSite() async throws {
        let defaults = try Self.temporaryDefaults()
        let store = DisclaimerConfirmationStore(defaults: defaults)

        var confirmed = await store.confirmedVersion(orgId: "a.example")
        XCTAssertNil(confirmed)

        await store.confirm(orgId: "a.example", version: "v1")
        await store.confirm(orgId: "b.example", version: "v2")

        confirmed = await store.confirmedVersion(orgId: "a.example")
        XCTAssertEqual(confirmed, "v1")
        let other = await store.confirmedVersion(orgId: "b.example")
        XCTAssertEqual(other, "v2")
    }

    func test_store_survivesARestart() async throws {
        let defaults = try Self.temporaryDefaults()
        let store = DisclaimerConfirmationStore(defaults: defaults)
        await store.confirm(orgId: "a.example", version: "v1")

        // A fresh store over the same defaults is a cold start.
        let restarted = DisclaimerConfirmationStore(defaults: defaults)
        let confirmed = await restarted.confirmedVersion(orgId: "a.example")
        XCTAssertEqual(confirmed, "v1")
    }

    func test_store_clearDropsOneSite() async throws {
        let defaults = try Self.temporaryDefaults()
        let store = DisclaimerConfirmationStore(defaults: defaults)
        await store.confirm(orgId: "a.example", version: "v1")
        await store.confirm(orgId: "b.example", version: "v2")

        await store.clear(orgId: "a.example")
        let cleared = await store.confirmedVersion(orgId: "a.example")
        XCTAssertNil(cleared)
        let kept = await store.confirmedVersion(orgId: "b.example")
        XCTAssertEqual(kept, "v2")
    }

    func test_store_clearAllDropsEverySite_forGood() async throws {
        let defaults = try Self.temporaryDefaults()
        let store = DisclaimerConfirmationStore(defaults: defaults)
        await store.confirm(orgId: "a.example", version: "v1")
        await store.confirm(orgId: "b.example", version: "v2")

        await store.clearAll()

        for site in ["a.example", "b.example"] {
            let current = await store.confirmedVersion(orgId: site)
            XCTAssertNil(current)
            let restarted = await DisclaimerConfirmationStore(defaults: defaults).confirmedVersion(orgId: site)
            XCTAssertNil(restarted)
        }
    }

    func test_gateWithStore_showsThenStaysSilentAfterConfirm() async throws {
        let defaults = try Self.temporaryDefaults()
        let store = DisclaimerConfirmationStore(defaults: defaults)
        let org = Self.organization(disclaimer: Self.disclaimer(version: "v1"))

        // First connect: nothing confirmed yet → show.
        var confirmedVersion = await store.confirmedVersion(orgId: org.id)
        XCTAssertNotNil(DisclaimerGate.pending(for: org, confirmedVersion: confirmedVersion, languageCode: "de"))

        // Person confirms the shown version.
        await store.confirm(orgId: org.id, version: "v1")

        // Next connect with the same version → silent.
        confirmedVersion = await store.confirmedVersion(orgId: org.id)
        XCTAssertNil(DisclaimerGate.pending(for: org, confirmedVersion: confirmedVersion, languageCode: "de"))
    }

    // MARK: - Helpers

    private static func disclaimer(version: String) -> OrganizationDisclaimer {
        OrganizationDisclaimer(de: "Deutscher Hinweis", en: "English notice", version: version)
    }

    private static func organization(disclaimer: OrganizationDisclaimer?) -> Organization {
        Organization(
            id: "studip.example.org",
            title: "Universität Musterstadt",
            shortTitle: "UMS",
            // swiftlint:disable:next force_unwrapping
            jsonApiBaseUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/")!,
            // swiftlint:disable:next force_unwrapping
            oauth2AuthorizeUrl: URL(string: "https://studip.example.org/dispatch.php/api/oauth2/authorize")!,
            // swiftlint:disable:next force_unwrapping
            oauth2TokenUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/app-connect/token")!,
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.3",
            features: [],
            disclaimer: disclaimer
        )
    }

    private static func temporaryDefaults() throws -> UserDefaults {
        let suite = "de.studapp2.open.tests.disclaimer.\(UUID().uuidString)"
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }
}
