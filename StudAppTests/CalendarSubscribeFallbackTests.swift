//
//  CalendarSubscribeFallbackTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The calendar-key route was announced, but the discovery is cached: when
//  the route answers that it is gone, the sheet switches to the manual way
//  with a hint; any other failure stays an error on the automatic way.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class CalendarSubscribeFallbackTests: XCTestCase {
    private static let orgId = "test.calendar-subscribe-fallback"

    override func tearDown() {
        try? ICalKeyStore().delete(forOrgId: Self.orgId)
        super.tearDown()
    }

    func test_routeGone_switchesToTheManualWayWithAHint() async {
        let model = await self.boundModel(answer: .switchedOff)
        XCTAssertTrue(model.isKeyFromStudIp)

        let url = await model.subscriptionFromStudIp()

        XCTAssertNil(url)
        XCTAssertFalse(model.isKeyFromStudIp)
        XCTAssertEqual(model.noticeMessageKey, "feat.schedule.subscribe.notice.manual")
        XCTAssertNil(model.errorMessageKey)
    }

    func test_otherFailure_staysOnTheAutomaticWay() async {
        let model = await self.boundModel(answer: .unavailable)

        _ = await model.subscriptionFromStudIp()

        XCTAssertTrue(model.isKeyFromStudIp)
        XCTAssertEqual(model.errorMessageKey, "feat.schedule.subscribe.error.fetch_failed")
        XCTAssertNil(model.noticeMessageKey)
    }

    func test_keyLimit_keepsItsOwnHint() async {
        let model = await self.boundModel(answer: .tooManyNewKeys)

        _ = await model.subscriptionFromStudIp()

        XCTAssertTrue(model.isKeyFromStudIp)
        XCTAssertEqual(model.errorMessageKey, "feat.schedule.subscribe.error.too_many_keys")
    }

    func test_noticeIsLocalized() {
        let key = "feat.schedule.subscribe.notice.manual"
        XCTAssertNotEqual(Bundle.main.localizedString(forKey: key, value: nil, table: nil), key)
    }

    /// The calendar app only knows the standard port. The plugin then sends
    /// no address, and neither has the app one.
    func test_siteOnAPortOfItsOwn_saysThatItCannotBeSubscribed() async {
        let model = await self.boundModel(
            answer: .key(IcalSubscription(key: "abcdefgh", subscribeUrl: nil)), host: "studip.example.org:8443"
        )

        let url = await model.subscriptionFromStudIp()

        XCTAssertNil(url)
        XCTAssertEqual(model.errorMessageKey, "feat.schedule.subscribe.error.not_subscribable")
    }

    func test_openingTheSheetAgain_dropsTheHintsOfTheLastVisit() async {
        let model = await self.boundModel(answer: .unavailable)
        _ = await model.subscriptionFromStudIp()

        await model.bind(orgId: Self.orgId)

        XCTAssertNil(model.errorMessageKey)
    }

    func test_reset_isConfirmedUntilTheNextSubscription() async {
        let model = await self.boundModel(answer: .unavailable)
        await model.resetKey()
        XCTAssertTrue(model.isKeyReset)

        _ = await model.subscriptionFromStudIp()
        XCTAssertFalse(model.isKeyReset)
    }

    private func boundModel(
        answer: IcalKeyAnswer, host: String = "studip.example.org"
    ) async -> CalendarSubscribeViewModel {
        let model = CalendarSubscribeViewModel(
            icalKeyStore: ICalKeyStore(),
            sessionStateRepository: OrgSessionRepository(orgId: Self.orgId, host: host),
            fetchSubscription: { _ in answer },
            resetKey: { _ in true }
        )
        await model.bind(orgId: Self.orgId)
        return model
    }
}

private actor OrgSessionRepository: SessionStateRepository {
    private let orgId: String
    private let host: String

    init(orgId: String, host: String) {
        self.orgId = orgId
        self.host = host
    }

    func loadCurrentSession() async throws -> SessionState? {
        let organization = Organization(
            id: self.orgId,
            title: "Universität Musterstadt",
            shortTitle: "UMS",
            jsonApiBaseUrl: URL(string: "https://\(self.host)/jsonapi.php/v1/")!,
            oauth2AuthorizeUrl: URL(string: "https://studip.example.org/dispatch.php/api/oauth2/authorize")!,
            oauth2TokenUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/app-connect/token")!,
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.2",
            features: [IcalKeyCapability.featureKey]
        )
        return try SessionState(
            orgId: self.orgId,
            loggedInAt: Date(),
            lastForegroundAt: Date(),
            orgSnapshot: JSONEncoder().encode(organization)
        )
    }

    func save(_: SessionState) async throws {}
    func updateLastForegroundAt(_: Date) async throws {}
    func updateLastBackgroundedAt(_: Date) async throws {}
    func updateLastSessionDidShowHomeAt(_: Date) async throws {}
    func clearCurrentSession() async throws {}
}
