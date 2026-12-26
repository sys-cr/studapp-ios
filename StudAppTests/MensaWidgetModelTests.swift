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

    private func makeModel(
        _ provider: any MensaDataProviding,
        now: @escaping () -> Date = Date.init
    ) -> MensaWidgetModel {
        let defaults = UserDefaults(suiteName: "mensa-widget-model-tests")!
        defaults.removePersistentDomain(forName: "mensa-widget-model-tests")
        return MensaWidgetModel(
            provider: provider,
            canteenIds: [6, 7],
            accountScope: "test",
            prefs: MensaPreferenceRepository(defaults: defaults),
            now: now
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
        let model = self.makeModel(MockMensaDataProvider.sampleCity())

        await model.loadIfNeeded()

        XCTAssertNil(model.currentStaleAsOf)
    }

    func test_failure_isErrorWithoutMarker() async {
        let model = self.makeModel(MockMensaDataProvider(error: .transport))

        await model.loadIfNeeded()

        XCTAssertEqual(model.pages.map(\.content), [.error, .error])
        XCTAssertNil(model.currentStaleAsOf)
    }

    // MARK: - Reload

    func test_nextDay_loadsThatDaysMenu() async throws {
        let provider = RecordingMensaProvider()
        let monday = try XCTUnwrap(Calendar.current.date(from: DateComponents(
            year: 2_026,
            month: 9,
            day: 28,
            hour: 20
        )))
        let clock = Clock(monday)
        let model = self.makeModel(provider, now: { clock.date })
        await model.loadIfNeeded()
        await model.loadIfNeeded()
        let firstDays = await provider.days
        XCTAssertEqual(firstDays.count, 2, "one request per canteen and day")

        clock.date = monday.addingTimeInterval(12 * 3_600)
        await model.loadIfNeeded()

        let days = await provider.days
        XCTAssertEqual(days.count, 4)
        XCTAssertTrue(try Calendar.current.isDate(XCTUnwrap(days.last), inSameDayAs: clock.date))
    }

    func test_refresh_replacesAnOfflineError() async {
        let provider = RecordingMensaProvider(isOffline: true)
        let model = self.makeModel(provider)
        await model.loadIfNeeded()
        XCTAssertEqual(model.pages.map(\.content), [.error, .error])

        await provider.goOnline()
        await model.reload()

        XCTAssertFalse(model.pages.contains { $0.content == .error })
    }

    func test_returningToTheTile_triesAFailedMenuAgain() async {
        let provider = RecordingMensaProvider(isOffline: true)
        let model = self.makeModel(provider)
        await model.loadIfNeeded()
        await provider.goOnline()

        await model.loadIfNeeded()

        XCTAssertFalse(model.pages.contains { $0.content == .error })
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

/// Serves the Musterstadt sample, every day marked as an outdated copy.
private struct StaleMensaProvider: MensaDataProviding {
    let staleAsOf: Date
    private let base = MockMensaDataProvider.sampleCity()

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

private final class Clock {
    var date: Date

    init(_ date: Date) {
        self.date = date
    }
}

/// Serves the Musterstadt sample, notes the days asked for and can be offline.
private actor RecordingMensaProvider: MensaDataProviding {
    private let base = MockMensaDataProvider.sampleCity()
    private var isOffline: Bool
    private(set) var days: [Date] = []

    init(isOffline: Bool = false) {
        self.isOffline = isOffline
    }

    func goOnline() {
        self.isOffline = false
    }

    func menus(canteenId: Int, on days: [Date]) async throws -> [Date: MensaDayMenu] {
        self.days += days
        if self.isOffline { throw URLError(.notConnectedToInternet) }
        return try await self.base.menus(canteenId: canteenId, on: days)
    }

    func canteen(canteenId: Int) async throws -> Canteen {
        if self.isOffline { throw URLError(.notConnectedToInternet) }
        return try await self.base.canteen(canteenId: canteenId)
    }
}
