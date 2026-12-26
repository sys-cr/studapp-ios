//
//  MensaWeekModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import StudIpUI
import XCTest

@MainActor
final class MensaWeekModelTests: XCTestCase {
    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        cal.locale = Locale(identifier: "de_DE")
        cal.firstWeekday = 2
        return cal
    }()

    private func day(_ dayOfMonth: Int, hour: Int = 0) -> Date {
        Self.calendar.date(from: DateComponents(year: 2_026, month: 9, day: dayOfMonth, hour: hour))!
    }

    private func makeModel(
        today: Date,
        provider: any MensaDataProviding = MockMensaDataProvider.sampleCity()
    ) -> MensaWeekModel {
        MensaWeekModel(
            provider: provider,
            canteenIds: [6, 7, 8],
            initialCanteenId: 6,
            calendar: Self.calendar,
            today: today
        )
    }

    // MARK: - Week computation

    func test_weekday_startsOnCurrentWeekWithTodaySelected() {
        // Wednesday 16 Sep 2026.
        let model = self.makeModel(today: self.day(16, hour: 12))

        XCTAssertEqual(model.days, (14 ... 18).map { self.day($0) })
        XCTAssertEqual(model.weeks[1], (21 ... 25).map { self.day($0) })
        XCTAssertEqual(model.selectedDay, self.day(16))
        XCTAssertFalse(model.isShowingNextWeek)
        XCTAssertFalse(model.canShowPreviousWeek)
        XCTAssertTrue(model.canShowNextWeek)
    }

    func test_saturday_startsOnNextWeekMonday() {
        let model = self.makeModel(today: self.day(19, hour: 10))

        XCTAssertTrue(model.isShowingNextWeek)
        XCTAssertEqual(model.days, (21 ... 25).map { self.day($0) })
        XCTAssertEqual(model.selectedDay, self.day(21))
        XCTAssertTrue(model.canShowPreviousWeek)
        XCTAssertFalse(model.canShowNextWeek)
    }

    func test_sunday_startsOnNextWeekMonday() {
        let model = self.makeModel(today: self.day(20, hour: 10))

        XCTAssertTrue(model.isShowingNextWeek)
        XCTAssertEqual(model.selectedDay, self.day(21))
    }

    func test_paging_selectsMondayThenTodayAgain() async {
        let model = self.makeModel(today: self.day(16, hour: 12))

        await model.showNextWeek()
        XCTAssertTrue(model.isShowingNextWeek)
        XCTAssertEqual(model.selectedDay, self.day(21))

        await model.showNextWeek() // already at the end – no-op
        XCTAssertTrue(model.isShowingNextWeek)

        await model.showPreviousWeek()
        XCTAssertFalse(model.isShowingNextWeek)
        XCTAssertEqual(model.selectedDay, self.day(16))
    }

    func test_weekendPagingBack_selectsMondayOfCurrentWeek() async {
        let model = self.makeModel(today: self.day(19, hour: 10))

        await model.showPreviousWeek()

        XCTAssertEqual(model.days, (14 ... 18).map { self.day($0) })
        XCTAssertEqual(model.selectedDay, self.day(14))
    }

    // MARK: - Lazy loading

    func test_load_fetchesOnlyTheVisibleWeek_andEachWeekOnce() async {
        let provider = RecordingMensaProvider()
        let model = self.makeModel(today: self.day(16, hour: 12), provider: provider)

        await model.load()
        var requests = await provider.dayRequests
        XCTAssertEqual(Set(requests.map(\.day)), Set((14 ... 18).map { self.day($0) }))

        await model.showNextWeek()
        requests = await provider.dayRequests
        XCTAssertEqual(requests.count, 10)
        XCTAssertEqual(Set(requests.suffix(5).map(\.day)), Set((21 ... 25).map { self.day($0) }))

        await model.showPreviousWeek()
        await model.showNextWeek()
        requests = await provider.dayRequests
        XCTAssertEqual(requests.count, 10, "Weeks already loaded are served from the cache")
        XCTAssertNotEqual(model.selectedContent, .loading)
        let calls = await provider.calls
        XCTAssertEqual(calls, 2, "one provider call per week, not one per day")
    }

    // MARK: - Outdated copy

    func test_staleCopy_exposesItsFetchTime_currentDataDoesNot() async {
        let fetched = self.day(16, hour: 9)
        let stale = self.makeModel(
            today: self.day(16, hour: 12), provider: RecordingMensaProvider(staleAsOf: fetched)
        )
        await stale.load()
        XCTAssertEqual(stale.selectedStaleAsOf, fetched)

        let fresh = self.makeModel(today: self.day(16, hour: 12), provider: RecordingMensaProvider())
        await fresh.load()
        XCTAssertNil(fresh.selectedStaleAsOf)
    }

    func test_providerFailure_isErrorState() async {
        let model = self.makeModel(
            today: self.day(16, hour: 12),
            provider: RecordingMensaProvider(base: MockMensaDataProvider(error: .transport))
        )
        await model.load()
        XCTAssertEqual(model.selectedContent, .error)
        XCTAssertNil(model.selectedStaleAsOf)
    }

    func test_failedWeek_isAskedForAgain() async {
        let provider = RecordingMensaProvider(base: MockMensaDataProvider(error: .transport))
        let model = self.makeModel(today: self.day(16, hour: 12), provider: provider)
        await model.load()

        await model.load()

        let calls = await provider.calls
        XCTAssertEqual(calls, 2)
    }

    func test_canteenSwitch_keepsWeekAndLoadsOnlyThatWeek() async {
        let provider = RecordingMensaProvider()
        let model = self.makeModel(today: self.day(16, hour: 12), provider: provider)
        await model.load()
        await model.showNextWeek()

        await model.selectCanteen(7)

        XCTAssertTrue(model.isShowingNextWeek)
        XCTAssertEqual(model.selectedDay, self.day(21))
        let canteen7 = await provider.dayRequests.filter { $0.canteenId == 7 }
        XCTAssertEqual(Set(canteen7.map(\.day)), Set((21 ... 25).map { self.day($0) }))
        XCTAssertEqual(model.selectedContent, .closed)
    }
}

/// Wraps the canned mock provider and records every day request.
private actor RecordingMensaProvider: MensaDataProviding {
    struct Request: Equatable {
        let canteenId: Int
        let day: Date
    }

    private let base: MockMensaDataProvider
    private let staleAsOf: Date?
    private(set) var dayRequests: [Request] = []
    private(set) var calls = 0

    init(base: MockMensaDataProvider = .sampleCity(), staleAsOf: Date? = nil) {
        self.base = base
        self.staleAsOf = staleAsOf
    }

    func menus(canteenId: Int, on days: [Date]) async throws -> [Date: MensaDayMenu] {
        self.calls += 1
        self.dayRequests += days.map { Request(canteenId: canteenId, day: $0) }
        return try await self.base.menus(canteenId: canteenId, on: days).mapValues { menu in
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
