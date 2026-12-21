//
//  SemesterSyncServiceTests.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests against ``SemesterSyncService``.
//
//  Stub the JSON:API via ``MockURLProtocol`` (same convention as
//  ``ScheduleSyncServiceTests``) and verify the actor upserts the
//  returned semesters into an in-memory repository.
//

@testable import StudIpCore
import XCTest

final class SemesterSyncServiceTests: StudIpTestCase {
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private static let orgId = "dev"

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    // MARK: - Happy path

    func test_sync_persistsReturnedSemesters() async throws {
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 200),
                Data(Self.twoSemesterJson.utf8)
            )
        }

        let repo = InMemorySemesterRepository()
        let service = SemesterSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: Self.baseURL,
                    tokenProvider: { "test-token" },
                    session: MockURLProtocol.makeSession()
                )
            },
            repository: repo
        )

        let count = await service.sync(orgId: Self.orgId)

        XCTAssertEqual(count, 2)
        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertEqual(stored.count, 2)
        XCTAssertTrue(stored.contains(where: { $0.id == "ws25-26" && $0.title == "Wintersemester 2025/26" }))
        XCTAssertTrue(stored.contains(where: { $0.id == "ss26" && $0.title == "Sommersemester 2026" }))
    }

    // MARK: - Failure: empty cache stays empty, no throw

    func test_sync_isBestEffort_swallowsClientErrors() async throws {
        // GIVEN: the JSON:API returns a 500.
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 500),
                Data(#"{"errors":[{"status":"500","title":"oops"}]}"#.utf8)
            )
        }

        let repo = InMemorySemesterRepository()
        let service = SemesterSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: Self.baseURL,
                    tokenProvider: { "test-token" },
                    session: MockURLProtocol.makeSession()
                )
            },
            repository: repo
        )

        // WHEN
        let count = await service.sync(orgId: Self.orgId)

        // THEN: nothing thrown, count is 0, cache untouched.
        XCTAssertEqual(count, 0)
        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertTrue(stored.isEmpty)
    }

    // MARK: - Fixtures

    private static let twoSemesterJson = #"""
    {
      "data": [
        {
          "type": "semesters",
          "id": "ws25-26",
          "attributes": {
            "title": "Wintersemester 2025/26",
            "token": "WS25/26",
            "start": "2025-10-01T00:00:00Z",
            "end": "2026-03-31T23:59:59Z",
            "start-of-lectures": "2025-10-13T00:00:00Z",
            "end-of-lectures": "2026-02-07T23:59:59Z",
            "visible": true,
            "is-current": false
          }
        },
        {
          "type": "semesters",
          "id": "ss26",
          "attributes": {
            "title": "Sommersemester 2026",
            "token": "SoSe26",
            "start": "2026-04-01T00:00:00Z",
            "end": "2026-09-30T23:59:59Z",
            "start-of-lectures": "2026-04-07T00:00:00Z",
            "end-of-lectures": "2026-07-17T23:59:59Z",
            "visible": true,
            "is-current": true
          }
        }
      ],
      "links": {
        "self": "https://hs.example/jsonapi.php/v1/semesters",
        "next": null
      }
    }
    """#
}

// MARK: - In-memory repository mock

private actor InMemorySemesterRepository: SemesterRepository {
    private var storage: [String: Semester] = [:] // key = "\(orgId)|\(id)"

    private func key(_ id: String, _ orgId: String) -> String {
        "\(orgId)|\(id)"
    }

    func upsert(_ semester: Semester) async throws {
        self.storage[self.key(semester.id, semester.orgId)] = semester
    }

    func upsertAll(_ semesters: [Semester]) async throws {
        for s in semesters {
            self.storage[self.key(s.id, s.orgId)] = s
        }
    }

    func find(id: String, orgId: String) async throws -> Semester? {
        self.storage[self.key(id, orgId)]
    }

    func all(forOrgId orgId: String) async throws -> [Semester] {
        self.storage.values
            .filter { $0.orgId == orgId }
            .sorted { $0.start < $1.start }
    }

    func current(forOrgId orgId: String) async throws -> Semester? {
        try await self.all(forOrgId: orgId).first(where: { $0.isCurrent })
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.storage = self.storage.filter { $0.value.orgId != orgId }
    }
}
