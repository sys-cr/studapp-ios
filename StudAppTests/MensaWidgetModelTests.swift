//
//  MensaWidgetModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The mensa tile's outdated-copy marker and the source notice both mensa
//  surfaces show under the card.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import StudIpUI
import XCTest

@MainActor
final class MensaWidgetModelTests: XCTestCase {
    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        cal.locale = Locale(identifier: "de_DE")
        return cal
    }()

    private func makeModel(_ provider: any MensaDataProviding) -> MensaWidgetModel {
        let defaults = UserDefaults(suiteName: "mensa-widget-model-tests")!
        defaults.removePersistentDomain(forName: "mensa-widget-model-tests")
        return MensaWidgetModel(
            provider: provider,
            canteenIds: [6, 7],
            accountScope: "test",
            prefs: MensaPreferenceRepository(defaults: defaults)
        )
    }

    // MARK: - Outdated copy

    func test_staleMenu_marksThePage() async {
        let fetched = Date(timeIntervalSince1970: 1_790_000_000)
        let model = self.makeModel(StaleMensaProvider(staleAsOf: fetched))

        await model.loadIfNeeded()

        XCTAssertEqual(model.currentStaleAsOf, fetched)
        XCTAssertNotEqual(model.pages.first?.content, .error, "an outdated copy is shown, not the error state")
    }

    func test_currentMenu_hasNoMarker() async {
        let model = self.makeModel(MockMensaDataProvider.sampleHannover())

        await model.loadIfNeeded()

        XCTAssertNil(model.currentStaleAsOf)
    }

    func test_failure_isErrorWithoutMarker() async {
        let model = self.makeModel(MockMensaDataProvider(error: .transport))

        await model.loadIfNeeded()

        XCTAssertEqual(model.pages.map(\.content), [.error, .error])
        XCTAssertNil(model.currentStaleAsOf)
    }

    // MARK: - Source notice

    func test_sourceNotice_linksToOpenMensaOverHttps() {
        let url = MensaSourceNotice.sourceURL
        XCTAssertEqual(url.host, "openmensa.org")
        XCTAssertTrue(ExternalLinkSanitizer.isSafe(url), "the link has to pass the external-link check to open")
    }

    func test_sourceNotice_isLocalized() throws {
        let german = try Self.table("de")
        let english = try Self.table("en")
        XCTAssertEqual(german["feat.mensa.source.label"], "Speiseplan: OpenMensa")
        XCTAssertEqual(english["feat.mensa.source.label"], "Menu data: OpenMensa")
        XCTAssertEqual(german["feat.mensa.stale_as_of %@"], "Stand: %@")
        XCTAssertEqual(english["feat.mensa.stale_as_of %@"], "As of %@")
    }

    func test_staleLabel_showsTimeToday_andDateOtherwise() throws {
        let now = try XCTUnwrap(Self.calendar.date(from: DateComponents(year: 2_026, month: 10, day: 1, hour: 13)))
        let sameDay = try XCTUnwrap(Self.calendar.date(from: DateComponents(
            year: 2_026,
            month: 10,
            day: 1,
            hour: 11,
            minute: 42
        )))
        let earlier = try XCTUnwrap(Self.calendar.date(from: DateComponents(
            year: 2_026,
            month: 9,
            day: 30,
            hour: 11,
            minute: 42
        )))

        let today = MensaSourceNotice.staleLabel(asOf: sameDay, now: now, calendar: Self.calendar)
        let yesterday = MensaSourceNotice.staleLabel(asOf: earlier, now: now, calendar: Self.calendar)

        XCTAssertTrue(today.contains("11:42"), today)
        XCTAssertFalse(today.contains("30"), today)
        XCTAssertTrue(yesterday.contains("11:42"), yesterday)
        XCTAssertTrue(yesterday.contains("30"), yesterday)
    }

    private static func table(_ language: String) throws -> [String: String] {
        let bundle = Bundle(for: AppDependencies.self)
        let path = try XCTUnwrap(
            bundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language)
        )
        return try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String])
    }
}

/// Serves the Hannover sample, every day marked as an outdated copy.
private struct StaleMensaProvider: MensaDataProviding {
    let staleAsOf: Date
    private let base = MockMensaDataProvider.sampleHannover()

    func menus(canteenId: Int, on days: [Date]) async throws -> [Date: MensaDayMenu] {
        try await self.base.menus(canteenId: canteenId, on: days).mapValues { menu in
            MensaDayMenu(
                canteenId: menu.canteenId, date: menu.date, closed: menu.closed, meals: menu.meals,
                staleAsOf: self.staleAsOf
            )
        }
    }

    func canteen(canteenId: Int) async throws -> Canteen {
        try await self.base.canteen(canteenId: canteenId)
    }
}
