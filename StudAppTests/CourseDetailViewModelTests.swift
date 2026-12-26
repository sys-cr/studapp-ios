//
//  CourseDetailViewModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The course page asks the server when it is pulled down, recovers from a
//  failed load that way, and keeps the course on screen while it loads again.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class CourseDetailViewModelTests: XCTestCase {
    private static let orgId = "course-page"
    private let controller = PersistenceController(inMemory: true)
    private lazy var courses = CoreDataCourseRepository(controller: self.controller)

    override func setUp() async throws {
        CannedServer.reset()
        CannedServer.respond(Self.server)
    }

    override func tearDown() async throws {
        CannedServer.reset()
    }

    func test_refresh_takesOverWhatChangedInStudIp() async throws {
        try await self.courses.upsert(Self.cached)
        let viewModel = self.makeViewModel()
        await viewModel.load()
        XCTAssertEqual(self.shown(viewModel)?.title, "Old title")

        await viewModel.refresh()

        let course = try XCTUnwrap(self.shown(viewModel))
        XCTAssertEqual(course.title, "New title")
        XCTAssertEqual(course.colorGroup, 4)
        XCTAssertEqual(course.semesterId, "listed")
    }

    func test_refresh_afterAFailedLoad_loadsTheCourse() async {
        CannedServer.respond { _ in .offline }
        let viewModel = self.makeViewModel()
        await viewModel.load()
        XCTAssertNil(self.shown(viewModel))

        CannedServer.respond(Self.server)
        await viewModel.refresh()

        XCTAssertEqual(self.shown(viewModel)?.title, "New title")
    }

    func test_loadingAgain_keepsTheCourseOnScreen() async throws {
        try await self.courses.upsert(Self.cached)
        let viewModel = self.makeViewModel()
        await viewModel.load()
        try await self.controller.deleteAllData(forOrgId: Self.orgId)
        CannedServer.hold("/courses/c1?")

        let again = Task { await viewModel.load() }
        await CannedServer.waitForRequest(containing: "/courses/c1?")
        XCTAssertNotNil(self.shown(viewModel))

        CannedServer.release("/courses/c1?")
        await again.value
    }

    // MARK: - Fixtures

    private static let cached = Course(
        id: "c1", orgId: orgId, semesterId: "listed", title: "Old title", colorGroup: 4
    )

    private nonisolated static func server(_ request: URLRequest) -> CannedServer.Reply {
        guard CannedServer.text(request).contains("/courses/c1?") else { return .init() }
        return .init(json: #"{"data":{"type":"courses","id":"c1","attributes":{"title":"New title","course-type":1}}}"#)
    }

    private func shown(_ viewModel: CourseDetailViewModel) -> Course? {
        guard case let .loaded(course, _) = viewModel.viewState else { return nil }
        return course
    }

    private func makeViewModel() -> CourseDetailViewModel {
        let events = CoreDataEventRepository(controller: self.controller)
        return CourseDetailViewModel(
            courseId: "c1",
            courseRepository: self.courses,
            semesterRepository: CoreDataSemesterRepository(controller: self.controller),
            eventRepository: events,
            eventSyncService: EventSyncService(clientProvider: { _ in CannedServer.client() }, repository: events),
            jsonApiClientFactory: CannedClientFactory.make(orgId: Self.orgId),
            sessionStateRepository: StubSession(orgId: Self.orgId)
        )
    }
}
