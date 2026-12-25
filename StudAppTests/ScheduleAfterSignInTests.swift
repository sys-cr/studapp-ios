//
//  ScheduleAfterSignInTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The timetable loads right after a sign-in, when the profile that names
//  the user id is still on its way.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class ScheduleAfterSignInTests: XCTestCase {
    private static let orgId = "schedule-probe.example"
    private let deps = AppDependencies.makeDefault()

    override func setUp() async throws {
        try await super.setUp()
        CannedServer.reset()
        try await self.deps.persistenceController.deleteAllData(forOrgId: Self.orgId)
        let now = Date()
        try await self.deps.sessionStateRepository.save(SessionState(
            orgId: Self.orgId, loggedInAt: now, lastForegroundAt: now, orgSnapshot: Data()
        ))
    }

    override func tearDown() async throws {
        CannedServer.reset()
        try? await self.deps.sessionStateRepository.clearCurrentSession()
        try? await self.deps.persistenceController.deleteAllData(forOrgId: Self.orgId)
        try await super.tearDown()
    }

    func test_timetableWaitsForTheProfile_thenLoadsForThatUser() async {
        CannedServer.respond { _ in
            .init(json: #"{"data":{"type":"users","id":"u-1","attributes":{"username":"u"}}}"#)
        }

        let userIds = await self.warmTimetable()

        XCTAssertEqual(userIds, ["u-1"])
    }

    func test_withoutAProfile_nothingIsRequestedForAnUnknownUser() async {
        CannedServer.respond { _ in .offline }

        let userIds = await self.warmTimetable()

        XCTAssertEqual(userIds, [])
    }

    /// Runs the cold-start step and returns the user ids it synced for.
    private func warmTimetable() async -> [String] {
        let sync = RecordingScheduleSync()
        let schedule = ScheduleWeekViewModel(
            scheduleSlotRepository: self.deps.scheduleSlotRepository,
            courseRepository: self.deps.courseRepository,
            semesterRepository: self.deps.semesterRepository,
            scheduleSync: sync
        )
        let model = MainTabBootstrapModel(dependencies: self.deps)
        model.profileVM = ProfileViewModel(
            profileRepository: self.deps.userProfileRepository,
            jsonApiClientFactory: CannedClientFactory.make(orgId: Self.orgId),
            sessionStateRepository: self.deps.sessionStateRepository
        )
        let shell = MainTabShellModel()
        await shell.loadSessionState(self.deps)

        await model.warmSchedule(schedule, shell: shell)
        return await sync.userIds
    }
}

private actor RecordingScheduleSync: ScheduleSyncing {
    private(set) var userIds: [String] = []

    @discardableResult
    func syncSchedule(forOrgId _: String, userId: String) async throws -> [ScheduleSlot] {
        self.userIds.append(userId)
        return []
    }

    func fetchSchedule(forOrgId _: String, userId _: String, semesterTimestamp _: Int?) async throws -> [ScheduleSlot] {
        []
    }
}
