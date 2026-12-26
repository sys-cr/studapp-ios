//
//  DSGVODataExporterTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  What the data export takes from the local store.
//

import StudIpCore
import StudIpPlatform
import XCTest

final class DSGVODataExporterTests: XCTestCase {
    private let moment = Date(timeIntervalSince1970: 1_800_000_000)
    private var controller: PersistenceController!

    override func setUp() {
        super.setUp()
        self.controller = PersistenceController(inMemory: true)
    }

    /// Own timetable and calendar entries are personal data, dates of a
    /// course are not.
    func test_bundle_carriesOwnDatesOnly() async throws {
        try await CoreDataScheduleSlotRepository(controller: self.controller).upsertAll([
            self.slot("own", origin: .personal), self.slot("cycle", origin: .course(courseId: "c1"))
        ])
        try await CoreDataEventRepository(controller: self.controller).upsertAll([
            self.event("own", courseId: nil), self.event("session", courseId: "c1")
        ])

        let bundle = try await self.exporter().exportBundle(forOrgId: "demo", appSettings: Self.settings)

        XCTAssertEqual(bundle.timetableEntries.map(\.id), ["own"])
        XCTAssertEqual(bundle.personalEvents.map(\.id), ["own"])
    }

    /// An export without the profile would pass for a complete one.
    func test_unreadableProfile_failsTheExport() async {
        let exporter = self.exporter(profiles: UnreadableProfiles())
        do {
            _ = try await exporter.exportBundle(forOrgId: "demo", appSettings: Self.settings)
            XCTFail("the profile could not be read")
        } catch {
            XCTAssertTrue(error is CocoaError)
        }
    }

    // MARK: - Helpers

    private static let settings = ExportedAppSettings(matomoOptIn: false)

    private func exporter(profiles: (any UserProfileRepository)? = nil) -> DSGVODataExporter {
        DSGVODataExporter(
            userProfileRepository: profiles ?? CoreDataUserProfileRepository(controller: self.controller),
            courseRepository: CoreDataCourseRepository(controller: self.controller),
            scheduleSlotRepository: CoreDataScheduleSlotRepository(controller: self.controller),
            eventRepository: CoreDataEventRepository(controller: self.controller),
            messageRepository: CoreDataMessageRepository(controller: self.controller),
            fileRefRepository: CoreDataFileRefRepository(controller: self.controller),
            blubberThreadRepository: CoreDataBlubberThreadRepository(controller: self.controller),
            blubberCommentRepository: CoreDataBlubberCommentRepository(controller: self.controller),
            blubberOutboxRepository: CoreDataBlubberOutboxRepository(controller: self.controller),
            blubberDraftStore: NoDraft(),
            forumDiscussionRepository: CoreDataForumDiscussionRepository(controller: self.controller),
            forumPostingRepository: CoreDataForumPostingRepository(controller: self.controller)
        )
    }

    private func slot(_ id: String, origin: ScheduleSlot.Origin) -> ScheduleSlot {
        ScheduleSlot(id: id, orgId: "demo", origin: origin, title: id, weekday: 1, start: .midnight, end: .midnight)
    }

    private func event(_ id: String, courseId: String?) -> Event {
        Event(
            id: id, orgId: "demo", courseId: courseId, title: id, start: self.moment, end: self.moment,
            mkdate: self.moment, chdate: self.moment
        )
    }
}

private actor UnreadableProfiles: UserProfileRepository {
    func upsert(_: UserProfile) async throws {}

    func find(forOrgId _: String) async throws -> UserProfile? {
        throw CocoaError(.fileReadCorruptFile)
    }

    func delete(forOrgId _: String) async throws {}
}

private struct NoDraft: BlubberDraftStore {
    func load(forOrgId _: String) -> BlubberPrivateChatDraft? {
        nil
    }

    func save(_: BlubberPrivateChatDraft?, forOrgId _: String) {}
}
