//
//  EventSyncRefusedCourseTests.swift
//  StudIpCoreTests
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  One course that refuses its dates must not keep the whole event sync
//  from completing: deleted dates go, and the cooldown applies. A course
//  that fails for another reason still holds both back.
//

@testable import StudIpCore
import XCTest

final class EventSyncRefusedCourseTests: StudIpTestCase {
    private static let orgId = "org-refused-course"
    private static let now = Date(timeIntervalSince1970: 1_790_000_000)

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    func test_refusedCourse_completesTheRun() async throws {
        for status in [403, 404] {
            let (stored, operation) = try await self.sync(courseStatus: status)
            XCTAssertEqual(stored, [], "a date deleted on the server goes (\(status))")
            XCTAssertEqual(operation?.lastSuccessAt, Self.now, "\(status)")
        }
    }

    func test_failingCourse_keepsRowsAndWatermark() async throws {
        let (stored, operation) = try await self.sync(courseStatus: 500)
        XCTAssertEqual(stored, ["gone"])
        XCTAssertNil(operation)
    }

    /// One full run with a single course answering `courseStatus`; returns the
    /// ids stored afterwards and the recorded run.
    private func sync(courseStatus: Int) async throws -> (stored: [String], operation: SyncOperation?) {
        MockURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/users/u-1/courses") {
                let body = #"{"data":[{"type":"courses","id":"c-1","attributes":{"title":"Logik"}}]}"#
                return (MockURLProtocol.jsonApiResponse(url: request.url!, status: 200), Data(body.utf8))
            }
            if path.hasSuffix("/courses/c-1/events") {
                let body = Data(#"{"errors":[{"status":"\#(courseStatus)"}]}"#.utf8)
                return (MockURLProtocol.jsonApiResponse(url: request.url!, status: courseStatus), body)
            }
            return try EmptyServer.route(request)
        }
        let repository = FaultEventRepository()
        try await repository.upsert(Event(
            id: "gone", orgId: Self.orgId, title: "Vorlesung",
            start: Self.now, end: Self.now, mkdate: Self.now, chdate: Self.now
        ))
        let operations = InMemorySyncOperationRepository()
        let service = EventSyncService(
            clientProvider: { _ in EmptyServer.makeClient() },
            repository: repository,
            syncOperationRepository: operations,
            now: { Self.now },
            sessionEpoch: SessionEpoch()
        )

        await service.syncAggregated(orgId: Self.orgId)

        return try await (
            repository.all(forOrgId: Self.orgId).map(\.id),
            operations.find(orgId: Self.orgId, resource: .events)
        )
    }
}
