//
//  CachedMensaProviderTests.swift
//  StudIpPlatformTests / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The cached OpenMensa provider: which requests it makes (one days list,
//  meals per open day), when the cache answers without a request, when an
//  outdated copy stands in, pruning, institution isolation and the wipe.
//

@testable import StudIpCore
@testable import StudIpPlatform
import XCTest

final class CachedMensaProviderTests: XCTestCase {
    private var directory: URL!
    private var store: MensaCacheStore!
    private var transport: FakeOpenMensa!
    private var clock: TestClock!

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return cal
    }()

    override func setUp() {
        super.setUp()
        self.directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("mensa-cache-\(UUID().uuidString)", isDirectory: true)
        self.store = MensaCacheStore(directory: self.directory)
        self.transport = FakeOpenMensa()
        // Wednesday 30 Sep 2026, noon.
        self.clock = TestClock(Self.date(30, hour: 12))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: self.directory)
        super.tearDown()
    }

    // MARK: - Fixtures

    /// A day of September / October 2026 (`day` > 30 counts into October).
    private static func date(_ day: Int, hour: Int = 0) -> Date {
        let (month, dayOfMonth) = day > 30 ? (10, day - 30) : (9, day)
        return self.calendar.date(from: DateComponents(year: 2_026, month: month, day: dayOfMonth, hour: hour))!
    }

    private func provider(scope: String = "uni-a") -> any MensaDataProviding {
        let clock = self.clock!
        return MensaService(fetcher: self.transport, store: self.store, calendar: Self.calendar, now: { clock.now })
            .provider(orgScope: scope)
    }

    /// Mon 28 Sep – Fri 2 Oct.
    private var week: [Date] {
        (28 ... 32).map { Self.date($0) }
    }

    private func advance(minutes: Double) {
        self.clock.now = self.clock.now.addingTimeInterval(minutes * 60)
    }

    // MARK: - Request shape

    func test_week_isOneDaysCall_plusMealsPerOpenDay() async throws {
        // Mon open, Tue closed, Wed open, Thu missing (no plan), Fri open.
        await self.transport.setPlanned([
            OpenMensaDay(date: "2026-09-28", closed: false),
            OpenMensaDay(date: "2026-09-29", closed: true),
            OpenMensaDay(date: "2026-09-30", closed: false),
            OpenMensaDay(date: "2026-10-02", closed: false)
        ])

        let menus = try await self.provider().menus(canteenId: 6, on: self.week)

        let daysCalls = await self.transport.daysCalls
        let mealsCalls = await self.transport.mealsCalls
        XCTAssertEqual(daysCalls.count, 1)
        XCTAssertEqual(daysCalls.first?.start, "2026-09-28", "the window starts on the week's Monday")
        XCTAssertEqual(daysCalls.first?.limit, 14, "this week and the next in one page")
        XCTAssertEqual(mealsCalls, ["2026-09-28", "2026-09-30", "2026-10-02"])

        XCTAssertEqual(menus.count, 5)
        XCTAssertEqual(menus[Self.date(29)]?.state, .closed)
        XCTAssertEqual(menus[Self.date(31)]?.state, .noPlan, "a date missing from the days list has no plan")
        XCTAssertEqual(menus[Self.date(28)]?.meals, FakeOpenMensa.dish)
        XCTAssertEqual(menus[Self.date(28)]?.closed, false)
        XCTAssertTrue(menus.values.allSatisfy { $0.staleAsOf == nil })
    }

    func test_tileThenWeek_reusesTheDaysList() async throws {
        await self.transport.setPlanned((28 ... 32).map { OpenMensaDay(date: Self.key($0), closed: false) })
        let provider = self.provider()

        _ = try await provider.dayMenu(canteenId: 6, on: Self.date(30, hour: 12))
        self.advance(minutes: 10)
        _ = try await provider.menus(canteenId: 6, on: self.week)

        let daysCalls = await self.transport.daysCalls.count
        let mealsCalls = await self.transport.mealsCalls
        XCTAssertEqual(daysCalls, 1, "the tile's days list already covered the week")
        XCTAssertEqual(mealsCalls.sorted(), ["2026-09-28", "2026-09-29", "2026-09-30", "2026-10-01", "2026-10-02"])
    }

    func test_sunday_windowCoversNextWeek() async throws {
        self.clock.now = Self.date(34, hour: 10) // Sunday 4 Oct
        let provider = self.provider()

        _ = try await provider.dayMenu(canteenId: 6, on: self.clock.now)
        _ = try await provider.menus(canteenId: 6, on: (35 ... 39).map { Self.date($0) })

        let daysCalls = await self.transport.daysCalls
        XCTAssertEqual(daysCalls.map(\.start), ["2026-09-28"], "Mon 28 Sep + 14 days reaches Sun 11 Oct")
    }

    func test_mealsNotFound_isNoPlan() async throws {
        await self.transport.setPlanned([OpenMensaDay(date: "2026-09-30", closed: false)])
        await self.transport.setMeals(nil, for: "2026-09-30")

        let menu = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))

        XCTAssertEqual(menu.state, .noPlan)
    }

    // MARK: - Freshness

    func test_freshEntry_answersWithoutRequest() async throws {
        await self.transport.setPlanned([OpenMensaDay(date: "2026-09-30", closed: false)])
        _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))
        await self.transport.resetCalls()

        self.advance(minutes: 59)
        let menu = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))

        let calls = await self.transport.totalCalls
        XCTAssertEqual(calls, 0, "within the hour the cache answers")
        XCTAssertEqual(menu.meals, FakeOpenMensa.dish)
        XCTAssertNil(menu.staleAsOf)
    }

    func test_entryExactlyAnHourOld_isFetchedAgain() async throws {
        _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))
        await self.transport.resetCalls()

        self.advance(minutes: 60)
        _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))

        let daysCalls = await self.transport.daysCalls.count
        XCTAssertEqual(daysCalls, 1)
    }

    func test_outdatedEntry_isFetchedAgain() async throws {
        await self.transport.setPlanned([OpenMensaDay(date: "2026-09-30", closed: false)])
        _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))
        await self.transport.resetCalls()

        self.advance(minutes: 61)
        await self.transport.setPlanned([OpenMensaDay(date: "2026-09-30", closed: true)])
        let menu = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))

        let daysCalls = await self.transport.daysCalls.count
        XCTAssertEqual(daysCalls, 1)
        XCTAssertEqual(menu.state, .closed, "the new status replaces the old one")
    }

    func test_timestampInTheFuture_countsAsOutdated() async throws {
        _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))
        await self.transport.resetCalls()

        self.advance(minutes: -30) // clock set back
        _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))

        let daysCalls = await self.transport.daysCalls.count
        XCTAssertEqual(daysCalls, 1)
    }

    // MARK: - Outdated copy

    func test_unreachable_servesOutdatedCopyWithItsFetchTime() async throws {
        await self.transport.setPlanned([OpenMensaDay(date: "2026-09-30", closed: false)])
        let fetchedAt = self.clock.now
        _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))

        for failure in [MensaError.transport, .http(status: 503), .http(status: 429), .malformedResponse] {
            self.advance(minutes: 120)
            await self.transport.fail(with: failure)
            let menu = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))
            XCTAssertEqual(menu.meals, FakeOpenMensa.dish, "\(failure)")
            XCTAssertEqual(menu.staleAsOf, fetchedAt, "\(failure)")
        }
    }

    func test_clientError_servesNoOutdatedCopy() async throws {
        await self.transport.setPlanned([OpenMensaDay(date: "2026-09-30", closed: false)])
        _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))

        self.advance(minutes: 120)
        await self.transport.fail(with: .http(status: 403))
        do {
            _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))
            XCTFail("a 4xx must not fall back to the cache")
        } catch {
            XCTAssertEqual(error as? MensaError, .http(status: 403))
        }
    }

    func test_unreachableWithoutCache_throws() async {
        await self.transport.fail(with: .transport)
        do {
            _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))
            XCTFail("nothing cached – nothing to show")
        } catch {
            XCTAssertEqual(error as? MensaError, .transport)
        }
    }

    func test_mealsFailure_afterFreshStatus_servesOutdatedDishes() async throws {
        await self.transport.setPlanned([OpenMensaDay(date: "2026-09-30", closed: false)])
        let fetchedAt = self.clock.now
        _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))

        self.advance(minutes: 90)
        await self.transport.failMeals(with: .http(status: 502))
        let menu = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))

        XCTAssertEqual(menu.meals, FakeOpenMensa.dish)
        XCTAssertEqual(menu.staleAsOf, fetchedAt, "shown as of the older dishes")
    }

    func test_partialFailure_returnsWhatResolves() async throws {
        await self.transport.setPlanned([
            OpenMensaDay(date: "2026-09-28", closed: true),
            OpenMensaDay(date: "2026-09-30", closed: false)
        ])
        await self.transport.failMeals(with: .http(status: 500))

        let menus = try await self.provider().menus(canteenId: 6, on: [Self.date(28), Self.date(30)])

        XCTAssertEqual(menus[Self.date(28)]?.state, .closed)
        XCTAssertNil(menus[Self.date(30)], "open day without dishes and without a copy is an error")
    }

    // MARK: - Canteen name

    func test_canteenName_cachedForAWeek_thenOutdatedCopyWhenUnreachable() async throws {
        _ = try await self.provider().canteen(canteenId: 6)
        self.advance(minutes: 6 * 24 * 60)
        _ = try await self.provider().canteen(canteenId: 6)
        var calls = await self.transport.canteenCalls
        XCTAssertEqual(calls, 1)

        self.advance(minutes: 2 * 24 * 60)
        await self.transport.fail(with: .transport)
        let canteen = try await self.provider().canteen(canteenId: 6)
        calls = await self.transport.canteenCalls
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(canteen.name, "Mensa 6")
    }

    func test_canteenName_clientError_throws() async throws {
        _ = try await self.provider().canteen(canteenId: 6)
        self.advance(minutes: 8 * 24 * 60)
        await self.transport.fail(with: .http(status: 404))
        do {
            _ = try await self.provider().canteen(canteenId: 6)
            XCTFail("expected the 404")
        } catch {
            XCTAssertEqual(error as? MensaError, .http(status: 404))
        }
    }

    // MARK: - Pruning, isolation, wipe

    func test_pastWeeksAndFarFuture_arePruned() async throws {
        await self.transport.setPlanned((28 ... 41).map { OpenMensaDay(date: Self.key($0), closed: false) })
        _ = try await self.provider().menus(canteenId: 6, on: self.week)
        var keys = await self.store.load(scope: "uni-a", canteenId: 6).entry.days.keys.sorted()
        XCTAssertEqual(keys.first, "2026-09-28")
        XCTAssertEqual(keys.count, 14)

        // Two weeks later: the week of 28 Sep and the next are over.
        self.advance(minutes: 14 * 24 * 60)
        _ = try await self.provider().dayMenu(canteenId: 6, on: self.clock.now)
        keys = await self.store.load(scope: "uni-a", canteenId: 6).entry.days.keys.sorted()
        XCTAssertEqual(keys.first, "2026-10-12", "nothing before this week's Monday")
        XCTAssertLessThanOrEqual(keys.count, CachedMensaProvider.retainedDays)
    }

    func test_retainedWindow_capsTheEntriesPerCanteen() async throws {
        // Asking far ahead stretches the window; the store keeps three weeks.
        _ = try await self.provider().menus(canteenId: 6, on: [Self.date(30), Self.date(60)])
        let limit = await self.transport.daysCalls.first?.limit
        XCTAssertEqual(limit, 33, "Mon 28 Sep through Fri 30 Oct in one page")
        let keys = await self.store.load(scope: "uni-a", canteenId: 6).entry.days.keys.sorted()
        XCTAssertEqual(keys.first, "2026-09-28")
        XCTAssertEqual(keys.last, "2026-10-18")
        XCTAssertEqual(keys.count, CachedMensaProvider.retainedDays)
    }

    func test_otherInstitution_isNotServed_andItsDataRemoved() async throws {
        _ = try await self.provider(scope: "uni-a").dayMenu(canteenId: 6, on: Self.date(30))
        await self.transport.resetCalls()

        _ = try await self.provider(scope: "uni-b").dayMenu(canteenId: 6, on: Self.date(30))

        let calls = await self.transport.daysCalls.count
        XCTAssertEqual(calls, 1, "another institution's cache is not used")
        let leftover = await self.store.load(scope: "uni-a", canteenId: 6).entry
        XCTAssertTrue(leftover.isEmpty, "writing for one institution removes the other's data")
    }

    func test_clearAll_emptiesTheCache() async throws {
        _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))
        var filled = await self.store.hasEntries()
        XCTAssertTrue(filled)

        await self.store.clearAll()

        filled = await self.store.hasEntries()
        XCTAssertFalse(filled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: self.directory.path))
    }

    func test_hasEntries_countsOnlyCacheFiles() async throws {
        try FileManager.default.createDirectory(
            at: self.directory.appendingPathComponent("uni-a"), withIntermediateDirectories: true
        )
        try Data().write(to: self.directory.appendingPathComponent("uni-a/leftover.tmp"))

        let filled = await self.store.hasEntries()

        XCTAssertFalse(filled)
    }

    func test_writePreparedBeforeClear_isDropped() async {
        let (_, generation) = await self.store.load(scope: "uni-a", canteenId: 6)
        await self.store.clearAll()
        var patch = MensaCacheEntry()
        patch.canteen = CachedCanteen(canteen: Canteen(id: 6, name: "Late"), fetchedAt: self.clock.now)

        await self.store.merge(
            patch, scope: "uni-a", canteenId: 6, generation: generation, retaining: "2026-09-28" ..< "2026-10-19"
        )

        let filled = await self.store.hasEntries()
        XCTAssertFalse(filled, "a fetch still running at sign-out must not refill the cache")
    }

    func test_unreadableFile_isDiscarded() async throws {
        _ = try await self.provider().dayMenu(canteenId: 6, on: Self.date(30))
        let file = self.directory.appendingPathComponent("uni-a/6.json")
        try Data("not json".utf8).write(to: file)

        let entry = await self.store.load(scope: "uni-a", canteenId: 6).entry

        XCTAssertTrue(entry.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    // MARK: - Merge

    func test_merge_keepsTheNewerPartOfEachDay() {
        let old = Date(timeIntervalSince1970: 1_000)
        let new = Date(timeIntervalSince1970: 2_000)
        let dish = [Meal(id: 9, name: "Alt", category: "", notes: [], prices: [:])]
        let withMeals = CachedDay(status: .open, statusFetchedAt: old, meals: dish, mealsFetchedAt: old)
        let newerStatus = CachedDay(status: .open, statusFetchedAt: new)

        let merged = withMeals.merged(with: newerStatus)
        XCTAssertEqual(merged.statusFetchedAt, new)
        XCTAssertEqual(merged.meals, dish, "dishes survive a newer status of the same open day")

        let closed = CachedDay(status: .closed, statusFetchedAt: new)
        XCTAssertNil(withMeals.merged(with: closed).meals, "a closed day carries no dishes")
        XCTAssertEqual(closed.merged(with: withMeals).status, .closed, "the older copy does not win")
    }

    private static func key(_ day: Int) -> String {
        OpenMensaDecoder.dayPathComponent(for: self.date(day), calendar: self.calendar)
    }
}

// MARK: - Test doubles

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date

    init(_ start: Date) {
        self.value = start
    }

    var now: Date {
        get { self.lock.withLock { self.value } }
        set { self.lock.withLock { self.value = newValue } }
    }
}

/// Scripted OpenMensa: planned days, dishes per day, failures; records calls.
private actor FakeOpenMensa: OpenMensaFetching {
    static let dish = [Meal(id: 1, name: "Linseneintopf", category: "EINTOPF", notes: [], prices: ["students": 2.3])]

    private var planned: [OpenMensaDay] = []
    private var mealsOverride: [String: [Meal]?] = [:]
    private var failure: MensaError?
    private var mealsFailure: MensaError?

    private(set) var daysCalls: [(start: String, limit: Int)] = []
    private(set) var mealsCalls: [String] = []
    private(set) var canteenCalls = 0

    var totalCalls: Int {
        self.daysCalls.count + self.mealsCalls.count + self.canteenCalls
    }

    func setPlanned(_ days: [OpenMensaDay]) {
        self.planned = days
    }

    func setMeals(_ meals: [Meal]?, for day: String) {
        self.mealsOverride[day] = .some(meals)
    }

    func fail(with error: MensaError) {
        self.failure = error
    }

    func failMeals(with error: MensaError) {
        self.mealsFailure = error
    }

    func resetCalls() {
        self.daysCalls = []
        self.mealsCalls = []
        self.canteenCalls = 0
    }

    func days(canteenId _: Int, start: String, limit: Int) async throws -> [OpenMensaDay] {
        self.daysCalls.append((start, limit))
        if let failure { throw failure }
        return self.planned.filter { $0.date >= start }.prefix(limit).map { $0 }
    }

    func meals(canteenId _: Int, day: String) async throws -> [Meal]? {
        self.mealsCalls.append(day)
        if let error = self.failure ?? self.mealsFailure { throw error }
        if let override = self.mealsOverride[day] { return override }
        return Self.dish
    }

    func canteen(canteenId: Int) async throws -> Canteen {
        self.canteenCalls += 1
        if let failure { throw failure }
        return Canteen(id: canteenId, name: "Mensa \(canteenId)")
    }
}
