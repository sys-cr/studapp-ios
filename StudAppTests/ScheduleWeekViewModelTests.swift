//
//  ScheduleWeekViewModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import os
@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class ScheduleWeekViewModelTests: XCTestCase {
    private static let orgId = "dev"
    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        cal.locale = Locale(identifier: "de_DE")
        cal.firstWeekday = 2
        return cal
    }()

    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private static let current = Semester(
        id: "sose26", orgId: orgId, title: "SoSe 2026",
        start: date(2_026, 4, 1), end: date(2_026, 9, 30),
        startOfLectures: date(2_026, 4, 13), endOfLectures: date(2_026, 7, 17),
        isCurrent: true
    )
    private static let past = Semester(
        id: "wise25", orgId: orgId, title: "WiSe 2025/26",
        start: date(2_025, 10, 1), end: date(2_026, 3, 31),
        startOfLectures: date(2_025, 10, 13), endOfLectures: date(2_026, 2, 6)
    )

    private var slotRepo: CoreDataScheduleSlotRepository!
    private var sync: FakeScheduleSync!

    private func makeViewModel(fetchFails: Bool = false) async throws -> ScheduleWeekViewModel {
        let controller = PersistenceController(inMemory: true)
        let semesterRepo = CoreDataSemesterRepository(controller: controller)
        try await semesterRepo.upsertAll([Self.current, Self.past])
        self.slotRepo = CoreDataScheduleSlotRepository(controller: controller)
        try await self.slotRepo.replaceAll(forOrgId: Self.orgId, with: [Self.slot("cached", weekday: 1)])
        self.sync = FakeScheduleSync(
            otherSemesterSlots: [Self.slot("past-1", weekday: 3)],
            fetchFails: fetchFails
        )
        let viewModel = ScheduleWeekViewModel(
            scheduleSlotRepository: self.slotRepo,
            courseRepository: CoreDataCourseRepository(controller: controller),
            semesterRepository: semesterRepo,
            scheduleSync: self.sync,
            calendar: Self.calendar,
            dateProvider: { Self.date(2_026, 9, 15) } // a Tuesday
        )
        viewModel.bind(orgId: Self.orgId, userId: "u-1")
        return viewModel
    }

    private func colourGroups(_ viewModel: ScheduleWeekViewModel) -> [Int?] {
        viewModel.weekRenderModel.days.flatMap(\.blocks).map(\.colorGroup)
    }

    private func blockIds(_ viewModel: ScheduleWeekViewModel) -> [String] {
        viewModel.weekRenderModel.days.flatMap(\.blocks).map(\.id)
    }

    // MARK: - Tests

    func test_changingACoursesColour_repaintsItsBlocks() async throws {
        let controller = PersistenceController(inMemory: true)
        let semesterRepo = CoreDataSemesterRepository(controller: controller)
        try await semesterRepo.upsertAll([Self.current])
        let courseRepo = CoreDataCourseRepository(controller: controller)
        try await courseRepo.upsert(
            Course(id: "c-1", orgId: Self.orgId, title: "Analysis", colorGroup: 2)
        )
        let slotRepo = CoreDataScheduleSlotRepository(controller: controller)
        try await slotRepo.replaceAll(
            forOrgId: Self.orgId,
            with: [Self.courseSlot("s-1", courseId: "c-1", weekday: 1)]
        )
        let viewModel = ScheduleWeekViewModel(
            scheduleSlotRepository: slotRepo,
            courseRepository: courseRepo,
            semesterRepository: semesterRepo,
            scheduleSync: FakeScheduleSync(otherSemesterSlots: [], fetchFails: false),
            calendar: Self.calendar,
            dateProvider: { Self.date(2_026, 9, 15) }
        )
        viewModel.bind(orgId: Self.orgId, userId: "u-1")
        await viewModel.loadFromCache()
        XCTAssertEqual(self.colourGroups(viewModel), [2])

        try await viewModel.changeColor(of: "c-1", to: 5)

        XCTAssertEqual(self.colourGroups(viewModel), [5])
    }

    func test_refresh_defaultsToCurrentSemester_andShowsTheCache() async throws {
        let viewModel = try await self.makeViewModel()

        await viewModel.refresh()

        XCTAssertEqual(viewModel.selectedSemesterId, "sose26")
        XCTAssertEqual(viewModel.semesters.map(\.id).sorted(), ["sose26", "wise25"])
        XCTAssertEqual(self.blockIds(viewModel), ["cached"])
        XCTAssertEqual(viewModel.weekRenderModel.days.map(\.isToday), [false, true, false, false, false])
        let syncCount = await self.sync.syncCount
        XCTAssertEqual(syncCount, 1)
    }

    func test_selectOtherSemester_fetchesItsTimestamp_andLeavesTheCacheAlone() async throws {
        let viewModel = try await self.makeViewModel()
        await viewModel.refresh()

        await viewModel.selectSemester("wise25")

        XCTAssertEqual(self.blockIds(viewModel), ["past-1"])
        let timestamps = await self.sync.fetchedTimestamps
        XCTAssertEqual(timestamps, [Self.past.scheduleTimestamp])
        let cached = try await self.slotRepo.all(forOrgId: Self.orgId)
        XCTAssertEqual(cached.map(\.id), ["cached"], "The cache keeps the current semester")
    }

    func test_switchingBackToCurrentSemester_showsTheCacheAgain() async throws {
        let viewModel = try await self.makeViewModel()
        await viewModel.refresh()
        await viewModel.selectSemester("wise25")

        await viewModel.selectSemester("sose26")

        XCTAssertEqual(self.blockIds(viewModel), ["cached"])
        let syncCount = await self.sync.syncCount
        XCTAssertEqual(syncCount, 2)
    }

    func test_failedFetchOfOtherSemester_showsErrorInsteadOfCurrentSlots() async throws {
        let viewModel = try await self.makeViewModel(fetchFails: true)
        await viewModel.refresh()

        await viewModel.selectSemester("wise25")

        XCTAssertEqual(viewModel.weekRenderModel.state, .error(messageKey: "feat.schedule.week.error.body"))
        XCTAssertTrue(self.blockIds(viewModel).isEmpty)
    }

    // MARK: - Empty cache

    private func makeViewModelWithEmptyCache() async throws -> ScheduleWeekViewModel {
        let viewModel = try await self.makeViewModel()
        try await self.slotRepo.replaceAll(forOrgId: Self.orgId, with: [])
        return viewModel
    }

    func test_emptyCache_isLoadingUntilTheFirstSyncAnswers() async throws {
        let viewModel = try await self.makeViewModelWithEmptyCache()

        await viewModel.loadFromCache()
        XCTAssertEqual(viewModel.weekRenderModel.state, .loading)

        await viewModel.refresh()
        XCTAssertEqual(viewModel.weekRenderModel.state, .loaded)
    }

    func test_emptyCache_failedSync_showsErrorUntilARetrySucceeds() async throws {
        let viewModel = try await self.makeViewModelWithEmptyCache()
        await self.sync.setSyncFails(true)

        await viewModel.refresh()
        XCTAssertEqual(viewModel.weekRenderModel.state, .error(messageKey: "feat.schedule.week.error.body"))

        await self.sync.setSyncFails(false)
        await viewModel.refresh()
        XCTAssertEqual(viewModel.weekRenderModel.state, .loaded)
    }

    func test_failedSync_keepsTheCachedSlots() async throws {
        let viewModel = try await self.makeViewModel()
        await self.sync.setSyncFails(true)

        await viewModel.refresh()

        XCTAssertEqual(self.blockIds(viewModel), ["cached"])
    }

    // MARK: - Save and print

    /// The profile did not load, so nobody knows the user yet: that is no
    /// empty timetable, and trying again asks for the account.
    func test_unknownAccount_showsAnError_untilARetryFindsIt() async throws {
        _ = try await self.makeViewModel()
        let account = OSAllocatedUnfairLock<(orgId: String, userId: String)?>(initialState: nil)
        let controller = PersistenceController(inMemory: true)
        let viewModel = ScheduleWeekViewModel(
            scheduleSlotRepository: self.slotRepo,
            courseRepository: CoreDataCourseRepository(controller: controller),
            semesterRepository: CoreDataSemesterRepository(controller: controller),
            scheduleSync: self.sync,
            resolveAccount: { account.withLock { $0 } }
        )
        await viewModel.refresh()
        XCTAssertEqual(viewModel.weekRenderModel.state, .error(messageKey: "feat.schedule.week.error.body"))

        let known = (orgId: Self.orgId, userId: "u-1")
        account.withLock { $0 = known }
        await viewModel.refresh()
        XCTAssertEqual(self.blockIds(viewModel), ["cached"])
    }

    func test_prepareForOutput_loadsTheTimetable() async throws {
        let viewModel = try await self.makeViewModel()
        XCTAssertFalse(viewModel.hasSlots)

        let isReady = await viewModel.prepareForOutput()

        XCTAssertTrue(isReady)
        XCTAssertEqual(self.blockIds(viewModel), ["cached"])
    }

    func test_prepareForOutput_refusesEmptyAndFailedTimetables() async throws {
        let empty = try await self.makeViewModelWithEmptyCache()
        let emptyIsReady = await empty.prepareForOutput()
        XCTAssertFalse(emptyIsReady)

        let failed = try await self.makeViewModelWithEmptyCache()
        await self.sync.setSyncFails(true)
        let failedIsReady = await failed.prepareForOutput()
        XCTAssertFalse(failedIsReady)
    }

    // MARK: - Fixtures

    /// A course-bound slot, so the block carries a course reference.
    private static func courseSlot(_ id: String, courseId: String, weekday: Int) -> ScheduleSlot {
        ScheduleSlot(
            id: id,
            orgId: self.orgId,
            origin: .course(courseId: courseId),
            title: id,
            description: nil,
            weekday: weekday,
            start: TimeOfDay(hour: 14, minute: 0)!,
            end: TimeOfDay(hour: 15, minute: 30)!
        )
    }

    private static func slot(_ id: String, weekday: Int) -> ScheduleSlot {
        ScheduleSlot(
            id: id,
            orgId: self.orgId,
            origin: .personal,
            title: id,
            description: nil,
            weekday: weekday,
            start: TimeOfDay(hour: 10, minute: 0)!,
            end: TimeOfDay(hour: 11, minute: 30)!
        )
    }
}

/// Records calls; `syncSchedule` leaves the cache as seeded by the test.
private actor FakeScheduleSync: ScheduleSyncing {
    private let otherSemesterSlots: [ScheduleSlot]
    private let fetchFails: Bool
    private var syncFails = false
    private(set) var syncCount = 0
    private(set) var fetchedTimestamps: [Int?] = []

    init(otherSemesterSlots: [ScheduleSlot], fetchFails: Bool) {
        self.otherSemesterSlots = otherSemesterSlots
        self.fetchFails = fetchFails
    }

    func setSyncFails(_ value: Bool) {
        self.syncFails = value
    }

    @discardableResult
    func syncSchedule(forOrgId orgId: String, userId: String) async throws -> [ScheduleSlot] {
        self.syncCount += 1
        if self.syncFails { throw URLError(.notConnectedToInternet) }
        return []
    }

    func fetchSchedule(forOrgId orgId: String, userId: String, semesterTimestamp: Int?) async throws -> [ScheduleSlot] {
        self.fetchedTimestamps.append(semesterTimestamp)
        if self.fetchFails { throw URLError(.notConnectedToInternet) }
        return self.otherSemesterSlots
    }
}
