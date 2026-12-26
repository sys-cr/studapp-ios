//
//  ScheduleWeekViewModel.swift
//  App / Features / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  View model for the timetable – a Mon–Fri template of the weekly
//  recurring course dates and personal entries of one semester.
//
//  Responsibility:
//    - Bind the active org / user (via `bind(orgId:userId:)`).
//    - Semester picker: list from ``SemesterRepository``, default is
//      the current semester.
//    - Current semester: slots from the ``ScheduleSlotRepository``
//      cache, refreshed via ``ScheduleSyncing/syncSchedule(forOrgId:userId:)``.
//    - Any other semester: fetched on demand and held in memory only,
//      so the cache (cold start, widget) always shows the current one.
//    - Project to the render model via ``ScheduleWeekProjection``.
//

import Foundation
import OSLog
import StudIpCore

@MainActor
@Observable
final class ScheduleWeekViewModel {
    // MARK: - Inputs

    private let scheduleSlotRepository: any ScheduleSlotRepository
    private let courseRepository: any CourseRepository
    private let semesterRepository: any SemesterRepository
    private let scheduleSync: any ScheduleSyncing
    private let calendar: Calendar
    private let dateProvider: () -> Date
    /// Finds the signed-in account when nobody has bound it yet.
    private let resolveAccount: @MainActor () async -> (orgId: String, userId: String)?

    // MARK: - Output / State

    private(set) var weekRenderModel = ScheduleWeekRenderModel(state: .loading, days: [])

    /// Visible semesters for the picker. Empty until the semester list
    /// has been synced (the picker stays hidden then).
    private(set) var semesters: [Semester] = []

    /// Semester whose slots are shown. `nil` until the list is known,
    /// which means the current semester.
    private(set) var selectedSemesterId: String?

    /// Active org ID and user ID – set by the tab wrapper via
    /// ``bind(orgId:userId:)`` once the session has loaded.
    private(set) var orgId: String?
    private(set) var userId: String?

    /// Default pick of the semester list – the one the cache holds.
    private var currentSemesterId: String?

    /// Slots of a non-current semester, kept in memory only. `nil` while
    /// they are being fetched.
    private var otherSemesterSlots: [ScheduleSlot]?
    private var otherSemesterFailed = false

    /// What is known about the current semester's slots on the server. An
    /// empty cache means "no slots" only once a sync has answered.
    private enum CurrentSemesterSync {
        case pending
        case answered
        case failed
    }

    private var currentSemesterSync = CurrentSemesterSync.pending

    // MARK: - Init

    init(
        scheduleSlotRepository: any ScheduleSlotRepository,
        courseRepository: any CourseRepository,
        semesterRepository: any SemesterRepository,
        scheduleSync: any ScheduleSyncing,
        calendar: Calendar = ScheduleWeekFormatting.defaultCalendar,
        dateProvider: @escaping () -> Date = { Date() },
        resolveAccount: @MainActor @escaping () async -> (orgId: String, userId: String)? = { nil }
    ) {
        self.scheduleSlotRepository = scheduleSlotRepository
        self.courseRepository = courseRepository
        self.semesterRepository = semesterRepository
        self.scheduleSync = scheduleSync
        self.calendar = calendar
        self.dateProvider = dateProvider
        self.resolveAccount = resolveAccount
    }

    // MARK: - Derived

    /// The selected semester, `nil` before the semester list is known.
    var selectedSemester: Semester? {
        self.semesters.first { $0.id == self.selectedSemesterId }
    }

    /// `true` when the cached (current) semester is on screen.
    private var showsCurrentSemester: Bool {
        self.selectedSemesterId == nil || self.selectedSemesterId == self.currentSemesterId
    }

    /// `true` while at least one slot is on screen; loading, failed and
    /// empty timetables have nothing to save or print.
    var hasSlots: Bool {
        self.weekRenderModel.state == .loaded
            && self.weekRenderModel.days.contains { $0.blocks.isEmpty == false }
    }

    // MARK: - Binding

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.schedule"
    )

    /// Sets the active tenant + user. Idempotent – calling twice with the
    /// same values is a no-op; a new tenant starts on its current semester.
    func bind(orgId: String, userId: String) {
        guard self.orgId != orgId || self.userId != userId else { return }
        self.orgId = orgId
        self.userId = userId
        self.selectedSemesterId = nil
        self.otherSemesterSlots = nil
        self.currentSemesterSync = .pending
        Self.logger.info(
            "Schedule bind: orgId=\(orgId, privacy: .private(mask: .hash)) userId=\(userId, privacy: .private(mask: .hash))"
        )
    }

    // MARK: - Colour

    /// Stores the colour of `courseId` and repaints its blocks.
    ///
    /// The timetable draws a block in its course's colour, so the choice
    /// belongs here as much as it does in the course list; the store is the
    /// same, the week is simply re-projected from the cache afterwards.
    func changeColor(of courseId: String, to group: Int) async throws {
        guard let orgId else { return }
        try await CourseColorService.local(courseRepository: self.courseRepository)
            .setColorGroup(group, courseId: courseId, orgId: orgId)
        await self.loadFromCache()
    }

    // MARK: - Load path

    /// Reads the semester list and the slots of the selected semester and
    /// re-projects. Does nothing while the account is unknown.
    func loadFromCache() async {
        guard let orgId else { return }
        await self.loadSemesters(orgId: orgId)
        do {
            let colorMap = try await self.courseColorMap(orgId: orgId)
            if let slots = try await self.selectedSemesterSlots(orgId: orgId) {
                self.render(slots: slots, colorMap: colorMap)
            } else {
                let failed = self.showsCurrentSemester
                    ? self.currentSemesterSync == .failed
                    : self.otherSemesterFailed
                let state = failed ? Self.errorState : .loading
                self.weekRenderModel = ScheduleWeekRenderModel(state: state, days: [])
            }
        } catch {
            self.weekRenderModel = ScheduleWeekRenderModel(state: Self.errorState, days: [])
        }
    }

    /// Full refresh: show what is known, pull the selected semester from
    /// the server, re-project. Sync errors keep the visible state.
    func refresh() async {
        // A new attempt shows the loading state instead of the last failure.
        if self.currentSemesterSync == .failed { self.currentSemesterSync = .pending }
        self.otherSemesterFailed = false
        if self.userId == nil, let account = await self.resolveAccount() {
            self.bind(orgId: account.orgId, userId: account.userId)
        }
        await self.loadFromCache()
        guard let orgId, let userId else {
            Self.logger.error("Schedule refresh skipped – the account is unknown")
            self.weekRenderModel = ScheduleWeekRenderModel(state: Self.errorState, days: [])
            return
        }
        if self.showsCurrentSemester {
            await self.syncCurrentSemester(orgId: orgId, userId: userId)
        } else if let semester = self.selectedSemester {
            await self.fetchOtherSemester(semester, orgId: orgId, userId: userId)
        }
        await self.loadFromCache()
    }

    /// Loads the timetable if none is on screen yet; `true` when there is
    /// one to save or print.
    func prepareForOutput() async -> Bool {
        if self.hasSlots == false { await self.refresh() }
        return self.hasSlots
    }

    /// Switches the semester whose recurring slots are shown and loads it.
    func selectSemester(_ id: String) async {
        guard id != self.selectedSemesterId else { return }
        self.selectedSemesterId = id
        self.otherSemesterSlots = nil
        self.otherSemesterFailed = false
        await self.refresh()
    }

    // MARK: - Steps

    private func loadSemesters(orgId: String) async {
        guard let all = try? await self.semesterRepository.all(forOrgId: orgId) else { return }
        self.semesters = all.filter(\.visible)
        self.currentSemesterId = SemesterSelector.currentSemester(in: all, now: self.dateProvider())?.id
        if self.selectedSemester == nil {
            self.selectedSemesterId = self.currentSemesterId
        }
    }

    private func syncCurrentSemester(orgId: String, userId: String) async {
        do {
            try await self.scheduleSync.syncSchedule(forOrgId: orgId, userId: userId)
            self.currentSemesterSync = .answered
        } catch {
            if self.currentSemesterSync != .answered { self.currentSemesterSync = .failed }
            Self.logger.error("Schedule sync failed: \(String(describing: error), privacy: .private(mask: .hash))")
        }
    }

    private func fetchOtherSemester(_ semester: Semester, orgId: String, userId: String) async {
        do {
            let slots = try await self.scheduleSync.fetchSchedule(
                forOrgId: orgId,
                userId: userId,
                semesterTimestamp: semester.scheduleTimestamp
            )
            // A newer selection wins; a late answer for an old one is dropped.
            guard self.selectedSemesterId == semester.id else { return }
            self.otherSemesterSlots = slots
            self.otherSemesterFailed = false
        } catch {
            Self.logger.error("Schedule fetch failed: \(String(describing: error), privacy: .private(mask: .hash))")
            if self.selectedSemesterId == semester.id, self.otherSemesterSlots == nil {
                self.otherSemesterFailed = true
            }
        }
    }

    /// Cached slots for the current semester, the in-memory ones otherwise;
    /// `nil` while the server has not answered and there is nothing to show.
    private func selectedSemesterSlots(orgId: String) async throws -> [ScheduleSlot]? {
        if self.showsCurrentSemester {
            let cached = try await self.scheduleSlotRepository.all(forOrgId: orgId)
            return cached.isEmpty && self.currentSemesterSync != .answered ? nil : cached
        }
        return self.otherSemesterSlots
    }

    private func courseColorMap(orgId: String) async throws -> [String: Int] {
        let courses = try await self.courseRepository.all(forOrgId: orgId)
        return Dictionary(
            courses.compactMap { course in course.colorGroup.map { (course.id, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func render(slots: [ScheduleSlot], colorMap: [String: Int]) {
        self.weekRenderModel = ScheduleWeekProjection.project(
            slots: slots,
            today: self.dateProvider(),
            calendar: self.calendar,
            configuration: ScheduleWeekProjection.Configuration(
                courseColorLookup: { courseId in colorMap[courseId] },
                voiceOverFormat: String(
                    localized: "feat.schedule.week.slot.voiceover.format",
                    defaultValue: "%1$@, %2$@ bis %3$@, %4$@"
                ),
                weekdayShortSymbols: ScheduleWeekFormatting.weekdayShortSymbols(calendar: self.calendar)
            )
        )
    }

    private static let errorState = ScheduleWeekRenderModel.LoadState.error(
        messageKey: "feat.schedule.week.error.body"
    )
}

// MARK: - Formatting helpers (non-isolated, callable from `@Sendable` closures)

/// Formatting helpers for the timetable. Deliberately **not**
/// `@MainActor` isolated so they remain callable from `@Sendable`
/// contexts.
enum ScheduleWeekFormatting {
    nonisolated static var defaultCalendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        return cal
    }

    /// Returns the short weekday symbols Mo..So in the order
    /// Mo = index 0. Apple returns `shortWeekdaySymbols` starting
    /// at Sunday (index 0), hence the re-mapping. The weekend is included
    /// because the timetable shows a Saturday or Sunday column when a slot
    /// falls on it.
    nonisolated static func weekdayShortSymbols(calendar: Calendar) -> [String] {
        let symbols = calendar.shortWeekdaySymbols
        guard symbols.count == 7 else {
            return ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
        }
        // Apple index 1..6 = Mon..Sat, index 0 = Sun.
        return Array(symbols[1 ... 6]) + [symbols[0]]
    }
}
