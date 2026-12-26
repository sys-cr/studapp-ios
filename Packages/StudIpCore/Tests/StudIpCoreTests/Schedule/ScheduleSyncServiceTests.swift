//
//  ScheduleSyncServiceTests.swift
//  StudIpCoreTests / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests against ``ScheduleSyncService``.
//
//  Verifies the docking of JsonApiClient pulls onto the repository
//  reconciles:
//    - Heterogeneous `data[]` is split into `personal` + `course-bound`
//      and persisted atomically via `replaceAll`.
//    - Only the current semester reaches the cache; other semesters are
//      fetched with `filter[timestamp]` and never persisted.
//
//  Network stubbing via ``MockURLProtocol`` (same convention as
//  ``FileUploadServiceTests``).
//

@testable import StudIpCore
import XCTest

final class ScheduleSyncServiceTests: StudIpTestCase {
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private static let orgId = "dev"
    private static let userId = "u-1"

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    // MARK: - Schedule

    func test_syncSchedule_persistsBothResourceTypes() async throws {
        // GIVEN: a heterogeneous schedule document with one personal
        // block + one course-bound cycle.
        MockURLProtocol.handler = { req in
            let json = Self.heterogeneousScheduleJson
            return (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 200),
                Data(json.utf8)
            )
        }

        let slotRepo = InMemoryScheduleSlotRepository()
        let service = ScheduleSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: Self.baseURL,
                    tokenProvider: { "test-token" },
                    session: MockURLProtocol.makeSession()
                )
            },
            scheduleSlotRepository: slotRepo
        )

        // WHEN
        let returned = try await service.syncSchedule(
            forOrgId: Self.orgId,
            userId: Self.userId
        )

        // THEN: both origins are persisted and returned.
        XCTAssertEqual(returned.count, 2)
        XCTAssertTrue(returned.contains(where: { $0.id == "se-1" && $0.origin == .personal }))
        XCTAssertTrue(returned.contains(where: { $0.id == "scd-7" && $0.origin == .course(courseId: "course-42") }))

        let stored = try await slotRepo.all(forOrgId: Self.orgId)
        XCTAssertEqual(stored.count, 2)
    }

    func test_syncSchedule_replaceAll_dropsStale() async throws {
        // GIVEN: an already populated repo + a server response that
        // no longer contains an old slot.
        let slotRepo = InMemoryScheduleSlotRepository()
        try await slotRepo.upsert(ScheduleSlot(
            id: "stale-1",
            orgId: Self.orgId,
            origin: .personal,
            title: "Alter Block",
            description: nil,
            weekday: 1,
            start: XCTUnwrap(TimeOfDay(hour: 8, minute: 0)),
            end: XCTUnwrap(TimeOfDay(hour: 9, minute: 0))
        ))

        MockURLProtocol.handler = { req in
            let json = Self.heterogeneousScheduleJson
            return (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 200),
                Data(json.utf8)
            )
        }

        let service = ScheduleSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: Self.baseURL,
                    tokenProvider: { "test-token" },
                    session: MockURLProtocol.makeSession()
                )
            },
            scheduleSlotRepository: slotRepo
        )

        // WHEN
        _ = try await service.syncSchedule(
            forOrgId: Self.orgId,
            userId: Self.userId
        )

        // THEN: stale slot gone, new slots present.
        let stored = try await slotRepo.all(forOrgId: Self.orgId)
        XCTAssertEqual(Set(stored.map(\.id)), Set(["se-1", "scd-7"]))
        let stale = try await slotRepo.find(id: "stale-1", orgId: Self.orgId)
        XCTAssertNil(stale)
    }

    /// A slot the app cannot read still exists on the server.
    func test_syncSchedule_keepsTheCachedRowOfAnUnreadableSlot() async throws {
        let slotRepo = InMemoryScheduleSlotRepository()
        let service = self.makeService(slotRepo: slotRepo)
        self.serve(Self.heterogeneousScheduleJson)
        _ = try await service.syncSchedule(forOrgId: Self.orgId, userId: Self.userId)

        self.serve(Self.heterogeneousScheduleJson.replacingOccurrences(of: #""weekday": 2"#, with: #""weekday": "Di""#))
        let returned = try await service.syncSchedule(forOrgId: Self.orgId, userId: Self.userId)

        XCTAssertEqual(Set(returned.map(\.id)), ["se-1", "scd-7"])
        let stored = try await slotRepo.all(forOrgId: Self.orgId)
        XCTAssertEqual(Set(stored.map(\.id)), ["se-1", "scd-7"])
    }

    func test_syncSchedule_nothingReadable_isAnErrorAndKeepsTheCache() async throws {
        let slotRepo = InMemoryScheduleSlotRepository()
        let service = self.makeService(slotRepo: slotRepo)
        self.serve(Self.heterogeneousScheduleJson)
        _ = try await service.syncSchedule(forOrgId: Self.orgId, userId: Self.userId)

        self.serve(Self.heterogeneousScheduleJson.replacingOccurrences(of: #""weekday""#, with: #""day""#))
        do {
            _ = try await service.syncSchedule(forOrgId: Self.orgId, userId: Self.userId)
            XCTFail("an answer without a readable slot is no empty timetable")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.code, "decode")
        }

        let stored = try await slotRepo.all(forOrgId: Self.orgId)
        XCTAssertEqual(stored.count, 2)
    }

    private func serve(_ json: String) {
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 200), Data(json.utf8))
        }
    }

    // MARK: - Session

    /// The answer of a request still in the air at sign-out belongs to the
    /// previous account and must not be written after the wipe.
    func test_syncSchedule_logoutDuringRequest_persistsNothing() async throws {
        let epoch = SessionEpoch()
        MockURLProtocol.handler = { req in
            epoch.advance()
            return (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 200),
                Data(Self.heterogeneousScheduleJson.utf8)
            )
        }
        let slotRepo = InMemoryScheduleSlotRepository()
        let service = self.makeService(slotRepo: slotRepo, epoch: epoch)

        do {
            _ = try await service.syncSchedule(forOrgId: Self.orgId, userId: Self.userId)
            XCTFail("a stale run must not return the previous account's schedule")
        } catch is CancellationError {}

        let stored = try await slotRepo.all(forOrgId: Self.orgId)
        XCTAssertTrue(stored.isEmpty)
    }

    // MARK: - Semester selection

    func test_syncSchedule_requestsCurrentSemesterWithoutTimestamp() async throws {
        let recorder = URLRecorder()
        MockURLProtocol.handler = { req in
            recorder.record(req.url!)
            return (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 200),
                Data(Self.heterogeneousScheduleJson.utf8)
            )
        }
        let service = self.makeService(slotRepo: InMemoryScheduleSlotRepository())

        _ = try await service.syncSchedule(forOrgId: Self.orgId, userId: Self.userId)

        let url = try XCTUnwrap(recorder.urls.first)
        let query = url.query?.removingPercentEncoding ?? ""
        XCTAssertFalse(query.contains("filter[timestamp]"))
    }

    func test_fetchSchedule_sendsSemesterTimestamp_andLeavesCacheUntouched() async throws {
        let recorder = URLRecorder()
        MockURLProtocol.handler = { req in
            recorder.record(req.url!)
            return (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 200),
                Data(Self.heterogeneousScheduleJson.utf8)
            )
        }
        let slotRepo = InMemoryScheduleSlotRepository()
        let cached = try ScheduleSlot(
            id: "current-1",
            orgId: Self.orgId,
            origin: .personal,
            title: "Aktuelles Semester",
            description: nil,
            weekday: 3,
            start: XCTUnwrap(TimeOfDay(hour: 10, minute: 0)),
            end: XCTUnwrap(TimeOfDay(hour: 11, minute: 0))
        )
        try await slotRepo.upsert(cached)
        let service = self.makeService(slotRepo: slotRepo)

        let returned = try await service.fetchSchedule(
            forOrgId: Self.orgId,
            userId: Self.userId,
            semesterTimestamp: 1_760_000_000
        )

        XCTAssertEqual(Set(returned.map(\.id)), ["se-1", "scd-7"])
        let url = try XCTUnwrap(recorder.urls.first)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertTrue(items.contains(URLQueryItem(name: "filter[timestamp]", value: "1760000000")))
        let stored = try await slotRepo.all(forOrgId: Self.orgId)
        XCTAssertEqual(stored.map(\.id), ["current-1"], "Another semester must not replace the cached one")
    }

    private func makeService(
        slotRepo: InMemoryScheduleSlotRepository,
        epoch: SessionEpoch = SessionEpoch()
    ) -> ScheduleSyncService {
        ScheduleSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: Self.baseURL,
                    tokenProvider: { "test-token" },
                    session: MockURLProtocol.makeSession()
                )
            },
            scheduleSlotRepository: slotRepo,
            sessionEpoch: epoch
        )
    }

    // MARK: - Test fixture JSON

    /// Heterogeneous schedule with one personal block (08:15–09:45 Mon)
    /// + one course-bound cycle (10:15–11:45 Tue, with recurrence + locations).
    private static let heterogeneousScheduleJson: String = #"""
    {
      "data": [
        {
          "type": "schedule-entries",
          "id": "se-1",
          "attributes": {
            "title": "Lernzeit",
            "description": "Selbststudium",
            "weekday": 1,
            "start": "08:15",
            "end": "09:45",
            "color": "FF8800"
          }
        },
        {
          "type": "seminar-cycle-dates",
          "id": "scd-7",
          "attributes": {
            "title": "Analysis I",
            "description": "Vorlesung",
            "weekday": 2,
            "start": "10:15",
            "end": "11:45",
            "locations": ["Audimax"],
            "recurrence": {
              "FREQ": "WEEKLY",
              "INTERVAL": 1,
              "DTSTART": "2026-04-15T08:15:00Z",
              "UNTIL": "2026-07-12T09:45:00Z",
              "EXDATES": []
            }
          },
          "relationships": {
            "owner": {
              "data": { "type": "courses", "id": "course-42" }
            }
          }
        }
      ]
    }
    """#
}

// MARK: - In-memory test doubles

/// In-memory repo mock – actor-isolated, same key logic as the Core Data implementation.
private actor InMemoryScheduleSlotRepository: ScheduleSlotRepository {
    private var storage: [String: ScheduleSlot] = [:] // key = "\(orgId)|\(id)"

    private func key(_ id: String, _ orgId: String) -> String {
        "\(orgId)|\(id)"
    }

    func upsert(_ slot: ScheduleSlot) async throws {
        self.storage[self.key(slot.id, slot.orgId)] = slot
    }

    func upsertAll(_ slots: [ScheduleSlot]) async throws {
        for slot in slots {
            self.storage[self.key(slot.id, slot.orgId)] = slot
        }
    }

    func replaceAll(forOrgId orgId: String, with slots: [ScheduleSlot]) async throws {
        // 1) Drop old org slots.
        self.storage = self.storage.filter { $0.value.orgId != orgId }
        // 2) Insert new ones.
        for slot in slots {
            self.storage[self.key(slot.id, slot.orgId)] = slot
        }
    }

    func find(id: String, orgId: String) async throws -> ScheduleSlot? {
        self.storage[self.key(id, orgId)]
    }

    func all(forOrgId orgId: String) async throws -> [ScheduleSlot] {
        self.storage.values
            .filter { $0.orgId == orgId }
            .sorted {
                if $0.weekday != $1.weekday { return $0.weekday < $1.weekday }
                return $0.start < $1.start
            }
    }

    func forWeekday(_ weekday: Int, orgId: String) async throws -> [ScheduleSlot] {
        try await self.all(forOrgId: orgId).filter { $0.weekday == weekday }
    }

    func forCourse(_ courseId: String, orgId: String) async throws -> [ScheduleSlot] {
        try await self.all(forOrgId: orgId).filter { $0.origin.courseId == courseId }
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.storage = self.storage.filter { $0.value.orgId != orgId }
    }
}

/// Thread-safe collector for the request URLs seen by the mock transport.
private final class URLRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URL] = []

    var urls: [URL] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.storage
    }

    func record(_ url: URL) {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.storage.append(url)
    }
}
