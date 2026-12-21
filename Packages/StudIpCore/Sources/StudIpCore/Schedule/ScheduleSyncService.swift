//
// ScheduleSyncService.swift
// StudIpCore / Schedule
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Sync glue between JsonApiClient and persistence for the timetable.
//
// Responsibilities:
// - Pulls via `JsonApiClient.fetchUserSchedule(...)`.
// - Only the current semester is cached; other semesters are fetched
//   on demand and never written to the repository.
// - Mapping via the domain mappers (ScheduleSlot.from(personalResource:orgId:)
//   and ScheduleSlot.from(courseCycleResource:orgId:courseId:)).
// - Atomic reconcile writes via ScheduleSlotRepository.replaceAll(forOrgId:with:).
//
// Architecture seam (same closure-wrapping pattern as FileUploadService):
// takes a @Sendable client provider so JsonApiClientFactory can stay in
// `StudIpPlatform` and `StudIpCore` keeps no platform dependency.
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// Timetable loading as seen by the view model – a seam for tests.
public protocol ScheduleSyncing: Sendable {
    /// Syncs the current semester into the cache and returns its slots.
    @discardableResult
    func syncSchedule(forOrgId orgId: String, userId: String) async throws -> [ScheduleSlot]

    /// Fetches the slots of any semester without touching the cache.
    func fetchSchedule(forOrgId orgId: String, userId: String, semesterTimestamp: Int?) async throws -> [ScheduleSlot]
}

/// Sync service for the timetable (course cycles + personal entries).
public actor ScheduleSyncService: ScheduleSyncing {
    private let clientProvider: @Sendable (String) async throws -> JsonApiClient
    private let scheduleSlotRepository: any ScheduleSlotRepository
    private let onScheduleSynced: (@Sendable (_ orgId: String, _ slots: [ScheduleSlot]) async -> Void)?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.schedule.sync"
    )

    /// Creates the service; `onScheduleSynced` is called with the slots after each successful sync.
    public init(
        clientProvider: @Sendable @escaping (String) async throws -> JsonApiClient,
        scheduleSlotRepository: any ScheduleSlotRepository,
        onScheduleSynced: (@Sendable (_ orgId: String, _ slots: [ScheduleSlot]) async -> Void)? = nil
    ) {
        self.clientProvider = clientProvider
        self.scheduleSlotRepository = scheduleSlotRepository
        self.onScheduleSynced = onScheduleSynced
    }

    // MARK: - Schedule

    /// Fetches the user's schedule of the **current** semester, persists it
    /// atomically via ScheduleSlotRepository.replaceAll(forOrgId:with:) and
    /// notifies `onScheduleSynced`.
    ///
    /// The cache only ever holds the current semester, so cold start and the
    /// widget always show it. Other semesters go through
    /// ``fetchSchedule(forOrgId:userId:semesterTimestamp:)``, which never
    /// touches the cache.
    ///
    /// - Parameters:
    ///   - orgId: Organization slug. Determines both the JsonApiClient
    ///     (token + base URL) and the tenant scope on reconcile.
    ///   - userId: Stud.IP user ID. Must belong to the OAuth session of
    ///     the given `orgId` – the server checks this via bearer token
    ///     (server authority).
    ///
    /// - Returns: The fresh slot list (values now in the local cache).
    ///   Ordering is not guaranteed – callers wanting a sorted view
    ///   should call ScheduleSlotRepository.all(forOrgId:).
    @discardableResult
    public func syncSchedule(
        forOrgId orgId: String,
        userId: String
    ) async throws -> [ScheduleSlot] {
        let timelineToken = BootTimeline.shared.beginInterval(BootPhase.syncSchedule, info: "orgId=\(orgId)")
        defer { BootTimeline.shared.endInterval(timelineToken) }

        let merged = try await self.fetchSchedule(forOrgId: orgId, userId: userId, semesterTimestamp: nil)
        try await self.scheduleSlotRepository.replaceAll(forOrgId: orgId, with: merged)

        // Sink hook for the widget writeback bridge in the app target.
        // StudIpCore itself knows neither WidgetKit nor UserDefaults app
        // groups; the app layer wires a closure here that writes the next
        // upcoming events into the app-group defaults bucket after each
        // successful schedule sync and triggers a WidgetKit reload.
        // The closure is optional – tests and sync without widget wiring
        // keep working.
        if let onScheduleSynced {
            await onScheduleSynced(orgId, merged)
        }

        return merged
    }

    /// Fetches a user's schedule for a semester and projects both resource
    /// types into ScheduleSlot. Does **not** persist anything.
    ///
    /// - Parameters:
    ///   - orgId: Organization slug (selects token + base URL).
    ///   - userId: Stud.IP user ID of the session.
    ///   - semesterTimestamp: Unix timestamp **inside** the desired
    ///     semester (see ``Semester/scheduleTimestamp``). `nil` → Stud.IP
    ///     picks the current semester.
    public func fetchSchedule(
        forOrgId orgId: String,
        userId: String,
        semesterTimestamp: Int?
    ) async throws -> [ScheduleSlot] {
        let client = try await self.clientProvider(orgId)
        let response = try await client.fetchUserSchedule(
            userId: userId,
            semesterTimestamp: semesterTimestamp
        )

        let personal = response.personalEntries.map {
            ScheduleSlot.from(personalResource: $0, orgId: orgId)
        }
        let courseSlots = response.courseCycles.compactMap { entry in
            ScheduleSlot.from(
                courseCycleResource: entry.cycle,
                orgId: orgId,
                courseId: entry.courseId
            )
        }
        let merged = personal + courseSlots

        // Diagnostic: log the per-weekday distribution so we can
        // tell apart "sparse demo data on one weekday" from "client
        // accidentally filters out lecturer slots" without needing
        // a server probe. INFO-level, no PII (counts only).
        let cycleCount = response.courseCycles.count
        let droppedCycles = cycleCount - courseSlots.count
        let weekdayHistogram: [Int: Int] = merged.reduce(into: [:]) { acc, slot in
            acc[slot.weekday, default: 0] += 1
        }
        // swiftlint:disable line_length
        Self.logger.info(
            "schedule sync: personal=\(personal.count, privacy: .public) cycles=\(courseSlots.count, privacy: .public) (\(droppedCycles, privacy: .public) dropped of \(cycleCount, privacy: .public)) weekdays=\(String(describing: weekdayHistogram), privacy: .public)"
        )
        // swiftlint:enable line_length

        return merged
    }
}
